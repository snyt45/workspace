require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "hook_cli"

RSpec.part do
  DOTFILES = Sandbox::DOTFILES
  HOOK = File.join(DOTFILES, "harness/guardrails/hook")
  SCAN = File.join(DOTFILES, "harness/guardrails/confidential/scan")
  WORD = "example-internal-word"
  KEY = Sandbox::FAKE_TOKEN

  let(:world) { Sandbox.new }
  after { world.cleanup }

  def repo = world.path("repo")

  def words(text = "#{WORD}\n") = world.write("words", text)

  def visibility(value)
    world.fake_command("gh", replies: { "repo view" => %({"visibility":"#{value}"}) })
  end

  def fake_stack(names, visibility: "PRIVATE")
    branches = names.map { { "name" => it, "isMerged" => false } }
    reply = JSON.generate("trunk" => "main", "currentBranch" => names.last, "branches" => branches)
    world.fake_command("gh", replies: { "stack view" => reply, "repo view" => %({"visibility":"#{visibility}"}) })
  end

  def stage(file, text)
    world.write("repo/#{file}", text)
    world.git(repo, "add", file)
  end

  def commit(file, text)
    stage(file, text)
    world.git(repo, "commit", "-q", "-m", "x")
  end

  def with_upstream
    world.git(world.folder("remote.git"), "init", "-q", "--bare", "-b", "main")
    commit("README.md", "clean\n")
    world.git(repo, "remote", "add", "origin", world.path("remote.git"))
    world.git(repo, "push", "-q", "-u", "origin", "main")
  end

  def feature_with_key
    world.git(repo, "switch", "-q", "-c", "feature")
    commit("key.rb", "TOKEN = \"#{KEY}\"\n")
    world.git(repo, "switch", "-q", "main")
  end

  def env(extra = {})
    { "TMPDIR" => world.root, "CONFIDENTIAL_WORDS" => world.path("words") }.merge(extra)
  end

  def hook(command, cwd: repo, session: command, extra_env: {})
    input = { session_id: session, cwd:, tool_input: { command: } }.to_json
    world.run_ruby(HOOK, "confidential", input:, env: env(extra_env))
  end

  def scan(*args, extra_env: {})
    world.run([RbConfig.ruby, SCAN, *args], chdir: repo, env: env(extra_env))
  end

  def verdict(result)
    return :broken unless result.success? && result.stderr.empty? && !result.output.include?(KEY)

    output = result.json
    return :pass if output.nil?

    decision = output.dig("hookSpecificOutput", "permissionDecision")
    return :deny if decision == "deny"
    return :notify if decision.nil? && !output["systemMessage"].to_s.empty?

    :broken
  end

  def reason(result) = result.json.dig("hookSpecificOutput", "permissionDecisionReason")

  before { world.git_repository("repo") }

  requirement "ステージした差分に鍵があると、confidential は、git commit を止める" do
    it "止める" do
      stage("config.rb", "# 設定\nTOKEN = \"#{KEY}\"\n")
      result = hook("git commit -m x")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include(Confidential::HookCli::SECRET_ADVICE)
      expect(reason(result)).not_to include(KEY)
    end
  end

  requirement "git commit -a を打つと、confidential は、ステージしていない追跡ファイルの変更も調べる" do
    it "調べる" do
      commit("config.rb", "TOKEN = nil\n")
      world.write("repo/config.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git commit -am x"))).to eq :deny
      expect(verdict(hook("git commit -m x"))).to eq :pass
    end
  end

  requirement "git commit の前に別の語や記号があっても、confidential は、ステージした差分を調べる" do
    it "調べる" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      commands = ["ls ; git commit -m x", "GIT_AUTHOR_NAME=x git commit -m x", "(git commit -m x)",
                  "cat <<EOF > memo.md\nnotes\nEOF\ngit commit -m x", "git commit -m 'it"]
      expect(commands.each_with_index.map { |command, i| verdict(hook(command, session: "s#{i}")) }).to all(eq :deny)
    end
  end

  requirement "別のフォルダから git -C や cd で打っても、confidential は、打つ先のリポジトリを調べる" do
    it "調べる" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git -C repo commit -m x", cwd: world.root, session: "a"))).to eq :deny
      expect(verdict(hook("cd repo && git add . && git commit -m x", cwd: world.root, session: "b"))).to eq :deny
    end
  end

  requirement "同じ指摘を続けて受けても、confidential は、2回目も止める" do
    it "止める" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git commit -m x", session: "s"))).to eq :deny
      expect(verdict(hook("git commit -m x", session: "s"))).to eq :deny
    end
  end

  requirement "git push を打つと、confidential は、送る元のコミットのうち追跡ブランチに無いものを調べる" do
    it "上流との差にあるコミットの鍵を調べる" do
      with_upstream
      expect(verdict(hook("git push"))).to eq :pass
      commit("config.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git push"))).to eq :deny
    end

    it "今いるブランチと違うブランチを送るときも調べる" do
      with_upstream
      feature_with_key
      expect(verdict(hook("git push origin feature"))).to eq :deny
      expect(verdict(hook("git push origin feature:main"))).to eq :deny
    end

    it "全部のブランチやタグを送るときも調べる" do
      with_upstream
      feature_with_key
      world.git(repo, "tag", "v1", "feature")
      commands = ["git push --all origin", "git push --branches origin", "git push --mirror origin", "git push --tags", "git push origin v1"]
      expect(commands.map { verdict(hook(it)) }).to all(eq :deny)
    end

    it "同じ名前のブランチを全部送る : でも調べる" do
      with_upstream
      world.git(repo, "switch", "-q", "-c", "feature")
      commit("clean.rb", "x = 1\n")
      world.git(repo, "push", "-q", "origin", "feature")
      world.git(repo, "tag", "feature")
      commit("key.rb", "TOKEN = \"#{KEY}\"\n")
      world.git(repo, "switch", "-q", "main")
      expect(verdict(hook("git push origin :"))).to eq :deny
      expect(verdict(hook("git push origin +:"))).to eq :deny
    end

    it "送り先が origin でないときは、そのリモートの追跡ブランチで調べる" do
      with_upstream
      commit("config.rb", "TOKEN = \"#{KEY}\"\n")
      world.git(repo, "push", "-q", "origin", "main")
      world.git(world.folder("fork.git"), "init", "-q", "--bare", "-b", "main")
      world.git(repo, "remote", "add", "fork", world.path("fork.git"))
      world.git(repo, "config", "branch.main.pushRemote", "fork")
      expect(verdict(hook("git push"))).to eq :deny
      world.git(repo, "config", "--unset", "branch.main.pushRemote")
      world.git(repo, "config", "remote.pushDefault", "fork")
      expect(verdict(hook("git push"))).to eq :deny
      world.git(repo, "config", "--unset", "remote.pushDefault")
      world.git(repo, "config", "branch.main.remote", "fork")
      expect(verdict(hook("git push"))).to eq :deny
      expect(verdict(hook("git push --repo=origin"))).to eq :pass
    end

    it "ブランチを消すだけの push では何も調べない" do
      with_upstream
      feature_with_key
      expect(verdict(hook("git push --delete origin feature"))).to eq :pass
      expect(verdict(hook("git push origin :feature"))).to eq :pass
    end

    it "公開リポジトリでは、送るコミットで足して後で消した行にある社内の語も止める" do
      visibility("PUBLIC")
      words
      with_upstream
      world.git(repo, "switch", "-q", "-c", "feature")
      commit("doc.md", "#{WORD}の設計\n")
      commit("doc.md", "clean\n")
      world.git(repo, "switch", "-q", "main")
      result = hook("git push origin feature")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("doc.md:1", WORD)
    end

    it "送るブランチの名前がフォルダと同じでも調べる" do
      visibility("PUBLIC")
      words
      with_upstream
      commit("docs/guide.md", "guide\n")
      world.git(repo, "push", "-q", "origin", "main")
      world.git(repo, "switch", "-q", "-c", "docs")
      commit("docs/note.md", "#{WORD}の設計\n")
      world.git(repo, "switch", "-q", "main")
      expect(verdict(hook("git push origin docs"))).to eq :deny
    end

    it "マージコミットの競合を解決して足した鍵と社内の語も調べる" do
      visibility("PUBLIC")
      words
      with_upstream
      commit("a.txt", "base\n")
      world.git(repo, "switch", "-q", "-c", "topic")
      commit("a.txt", "topic\n")
      world.git(repo, "switch", "-q", "main")
      commit("a.txt", "main\n")
      world.run(["git", "merge", "topic"], chdir: repo)
      stage("a.txt", "TOKEN = \"#{KEY}\"\n")
      stage("b.txt", "#{WORD}の設計\n")
      world.git(repo, "commit", "-q", "-m", "merge")
      result = hook("git push")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("Possible secrets", "a.txt:1", "Internal words", "b.txt:1", WORD)
    end
  end

  requirement "git push で追跡ブランチが無いか送る元を読めないとき、confidential は、送る元からたどれるか手元全部のコミットを調べる" do
    it "追跡ブランチにある鍵では止めず、ブランチで足した鍵で止める" do
      with_upstream
      commit("config.rb", "TOKEN = \"#{KEY}\"\n")
      world.git(repo, "push", "-q", "origin", "main")
      world.git(repo, "switch", "-q", "-c", "topic")
      commit("clean.rb", "x = 1\n")
      expect(verdict(hook("git push -u origin topic"))).to eq :pass
      commit("old.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git push -u origin topic"))).to eq :deny
    end

    it "追跡ブランチが無いリモートへの最初の push では、送る元からたどれるコミットを全部調べる" do
      world.git(world.folder("remote.git"), "init", "-q", "--bare", "-b", "main")
      commit("config.rb", "TOKEN = \"#{KEY}\"\n")
      world.git(repo, "remote", "add", "origin", world.path("remote.git"))
      expect(verdict(hook("git push -u origin main"))).to eq :deny
    end

    it "送る元を git の版として読めないときは、手元の全部のブランチとタグを調べる" do
      with_upstream
      feature_with_key
      expect(verdict(hook("git push origin $BRANCH"))).to eq :deny
    end
  end

  requirement "gh stack の送る命令では、confidential は、スタックのブランチのコミットを調べる" do
    it "スタックの下のブランチで足した鍵も調べて止める" do
      with_upstream
      world.git(repo, "switch", "-q", "-c", "a")
      commit("old.rb", "TOKEN = \"#{KEY}\"\n")
      world.git(repo, "switch", "-q", "-c", "b")
      commit("clean.rb", "x = 1\n")
      fake_stack(%w[a b])
      commands = ["gh stack push", "gh stack submit", "gh stack sync"]
      expect(commands.map { |command| verdict(hook(command)) }).to all(eq :deny)
    end

    it "--remote の送り先の追跡ブランチで範囲を決める" do
      with_upstream
      world.git(repo, "switch", "-q", "-c", "a")
      commit("key.rb", "TOKEN = \"#{KEY}\"\n")
      world.git(world.folder("fork.git"), "init", "-q", "--bare", "-b", "main")
      world.git(repo, "remote", "add", "fork", world.path("fork.git"))
      world.git(repo, "push", "-q", "fork", "a")
      fake_stack(%w[a])
      expect(verdict(hook("gh stack push"))).to eq :deny
      expect(verdict(hook("gh stack push --remote fork"))).to eq :pass
      expect(verdict(hook("gh stack push --remote=fork"))).to eq :pass
    end

    it "スタックのブランチを読めないときは、手元の全部のブランチを調べる" do
      with_upstream
      feature_with_key
      world.fake_command("gh", exit_code: 1)
      expect(verdict(hook("gh stack push"))).to eq :deny
      world.fake_command("gh", replies: { "stack view" => %({"trunk":"main","branches":[]}) })
      expect(verdict(hook("gh stack push", session: "empty"))).to eq :deny
      fake_stack(%w[gone main])
      expect(verdict(hook("gh stack push", session: "gone"))).to eq :deny
    end

    it "同じ名前のタグがあってもブランチのコミットを調べる" do
      with_upstream
      world.git(repo, "tag", "a")
      world.git(repo, "switch", "-q", "-c", "a")
      commit("key.rb", "TOKEN = \"#{KEY}\"\n")
      fake_stack(%w[a])
      expect(verdict(hook("gh stack push"))).to eq :deny
    end

    it "スタックに入っていないブランチにある鍵では止めない" do
      with_upstream
      feature_with_key
      world.git(repo, "switch", "-q", "-c", "a")
      commit("clean.rb", "x = 1\n")
      fake_stack(%w[a])
      expect(verdict(hook("gh stack push"))).to eq :pass
    end
  end

  requirement "公開リポジトリで gh stack の送る命令を打つと、confidential は、足された行の社内の語も止める" do
    it "足して後で消した行にある社内の語も止める" do
      words
      with_upstream
      world.git(repo, "switch", "-q", "-c", "a")
      commit("doc.md", "#{WORD}の設計\n")
      commit("doc.md", "clean\n")
      fake_stack(%w[a], visibility: "PUBLIC")
      result = hook("gh stack push")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("doc.md:1", WORD)
    end
  end

  requirement "送る物を変える命令の後に送る命令をつなぐと、confidential は、鍵が無くても止める" do
    it "git push も gh stack push も止め、分けて打つように伝える" do
      with_upstream
      results = ["git add . && git commit -m x && git push", "git commit -am x; gh stack push"].map { hook(it) }
      expect(results.map { verdict(it) }).to eq %i[deny deny]
      expect(results.map { reason(it) }).to all(include("separate command"))
    end

    it "push が先なら、今までどおりステージした差分を調べる" do
      with_upstream
      expect(verdict(hook("git push && git commit -m x"))).to eq :pass
      stage("key.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git push && git commit -m x"))).to eq :deny
    end
  end

  requirement "git commit・git push・gh stack の送る命令以外なら、confidential は、何も調べない" do
    it "調べない" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      world.fake_command("gh", exit_code: 1)
      commands = ["git status", "gh stack view", "gh stack init", "gh stack add b"]
      expect(commands.map { |command| verdict(hook(command)) }).to all(eq :pass)
      expect(world.calls("gh")).to be_empty
    end
  end

  requirement "git のリポジトリの外では、confidential は、何も調べない" do
    it "調べない" do
      expect(verdict(hook("git commit -m x", cwd: world.folder("plain")))).to eq :pass
      expect(verdict(hook("git push", cwd: world.folder("plain")))).to eq :pass
    end
  end

  requirement "ステージした鍵に scan staged を打つと、confidential は、ファイル・行・種類だけを返す" do
    it "返す" do
      stage("config.rb", "# 設定\nTOKEN = \"#{KEY}\"\n")
      result = scan("staged")
      findings = result.stdout.lines.map { JSON.parse(it) }
      expect(result.exit_code).to eq 1
      expect(findings.size).to eq 1
      expect([findings.first["kind"], findings.first["text"].include?("config.rb:2"), result.output.include?(KEY)]).to eq ["secret", true, false]
    end
  end

  requirement "scan tracked を打つと、confidential は、変えた追跡ファイルの鍵を見つける" do
    it "見つける" do
      commit("config.rb", "TOKEN = nil\n")
      world.write("repo/config.rb", "TOKEN = \"#{KEY}\"\n")
      result = scan("tracked")
      expect(result.exit_code).to eq 1
      expect(JSON.parse(result.stdout)["text"]).to include("config.rb:1")
    end
  end

  requirement "scan range に範囲を渡すと、confidential は、渡された範囲の鍵だけを見つける" do
    it "見つける" do
      commit("config.rb", "TOKEN = nil\n")
      commit("old.rb", "TOKEN = \"#{KEY}\"\n")
      world.write("repo/config.rb", "TOKEN = \"#{KEY}\"\n")
      result = scan("range", "HEAD~1..HEAD")
      expect(result.exit_code).to eq 1
      expect(JSON.parse(result.stdout)["text"]).to include("old.rb:1")
      expect(result.stdout).not_to include("config.rb")
    end
  end

  requirement "scan files にファイルを渡すと、confidential は、渡されたファイルの鍵だけを見つける" do
    it "見つける" do
      commit("config.rb", "TOKEN = nil\n")
      world.write("repo/config.rb", "TOKEN = \"#{KEY}\"\n")
      world.write("repo/new.rb", "TOKEN = \"#{KEY}\"\n")
      result = scan("files", "new.rb")
      expect(result.exit_code).to eq 1
      expect(JSON.parse(result.stdout)["text"]).to include("new.rb:1")
      expect(result.stdout).not_to include("config.rb")
    end
  end

  requirement "公開リポジトリで足した行の中身が「++ b/」で始まり社内の語が入っていると、confidential は、git commit を止める" do
    it "止める" do
      visibility("PUBLIC")
      words
      stage("doc.md", "++ b/#{WORD}\n")
      result = hook("git commit -m x")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("doc.md:1", WORD)
    end
  end

  requirement "confidential は、日本語のファイル名を、引用符を付けずに指摘に出す" do
    it "出す" do
      visibility("PUBLIC")
      words
      stage("日本語.txt", "#{WORD}の設計\n")
      result = hook("git commit -m x")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("日本語.txt:1", WORD)
    end
  end

  requirement "公開リポジトリでは、confidential は、社内の語を行まで示して止める" do
    it "止める" do
      visibility("PUBLIC")
      words
      stage("doc.md", "概要\n#{WORD}の設計\n")
      result = hook("git commit -m x")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("doc.md:2", WORD, Confidential::HookCli::WORD_ADVICE)
      expect(reason(result)).to include("Retrying will not pass", ".gitleaksignore", "gitleaks:allow", "confidential:allow")
      expect(reason(result)).not_to include("run the same operation again")
    end

    it "行に許可の書き方があれば、その行だけ通す" do
      visibility("PUBLIC")
      words
      stage("doc.md", "#{WORD}の設計 confidential:allow\n#{WORD}の別の行\n")
      result = hook("git commit -m x")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("doc.md:2")
      expect(reason(result)).not_to include("doc.md:1")
    end
  end

  requirement "非公開リポジトリでは、confidential は、社内の語を調べない" do
    it "調べない" do
      visibility("PRIVATE")
      words
      stage("doc.md", "概要\n#{WORD}の設計\n")
      expect(verdict(hook("git commit -m x"))).to eq :pass
    end
  end

  requirement "公開かどうかを1度調べたあと、confidential は、短い間は調べ直さない" do
    it "調べ直さない" do
      visibility("PUBLIC")
      words
      stage("doc.md", "概要\n#{WORD}の設計\n")
      expect(verdict(hook("git commit -m x", session: "s1"))).to eq :deny
      expect(verdict(hook("git commit -m y", session: "s2"))).to eq :deny
      expect(world.calls("gh").size).to eq 1
    end
  end

  requirement "公開かどうか分からないとき、confidential は、社内の語を調べずに、知らせて通す" do
    it "知らせて通す" do
      world.fake_command("gh", exit_code: 1)
      words
      stage("doc.md", "概要\n#{WORD}の設計\n")
      expect(verdict(hook("git commit -m x"))).to eq :notify
    end
  end

  requirement "社内の語の一覧が無いと、confidential は、公開かどうかを調べない" do
    it "調べない" do
      visibility("PUBLIC")
      stage("doc.md", "概要\n#{WORD}の設計\n")
      expect(verdict(hook("git commit -m x"))).to eq :pass
      expect(world.calls("gh")).to be_empty
    end
  end

  requirement "gitleaks が無いとき、confidential は、鍵を調べなかった理由を出して、止めない" do
    it "止めない" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      missing = { "HOME" => world.root, "PATH" => [world.path("bin"), File.dirname(RbConfig.ruby), "/usr/bin", "/bin"].join(":") }
      result = hook("git commit -m x", extra_env: missing)
      expect(verdict(result)).to eq :notify
      scanned = scan("staged", extra_env: missing)
      expect([scanned.exit_code, scanned.stderr.empty?]).to eq [2, false]
    end
  end

  requirement "gitleaks が失敗すると、confidential は、鍵を調べなかった理由を出して、止めない" do
    it "止めない" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      world.fake_command("gitleaks", exit_code: 2, then_ruby: "warn \"gitleaks-broke\"")
      result = hook("git commit -m x")
      expect(verdict(result)).to eq :notify
      expect(result.json["systemMessage"]).to include("gitleaks-broke")
      scanned = scan("staged")
      expect([scanned.exit_code, scanned.stderr.include?("gitleaks-broke")]).to eq [2, true]
    end
  end

  requirement "社内の語の一覧が壊れていると、confidential は、理由を出して操作を止める" do
    it "止める" do
      words("(\n")
      stage("doc.md", "概要\n#{WORD}の設計\n")
      result = hook("git commit -m x")
      expect(result.exit_code).to eq 2
      expect(result.stderr).to match(%r{\Aconfidential/hook: .+})
    end
  end

  requirement "scan の使い方を間違えると、confidential は、使い方を出して終わる" do
    it "終わる" do
      result = scan("range")
      expect(result.exit_code).to eq 64
      expect(result.stderr).to include("usage")
    end
  end
end
