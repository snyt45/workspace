require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "hook_cli"

RSpec.part do
  DOTFILES = Sandbox::DOTFILES
  HOOK = File.join(DOTFILES, "harness/guardrails/hook")
  WORD = "example-internal-word"
  KEY = Sandbox::FAKE_TOKEN

  let(:world) { Sandbox.new }
  after { world.cleanup }

  def repo = world.path("repo")

  def words(text = "#{WORD}\n") = world.write("words", text)

  def remote = world.git(repo, "config", "remote.hub.url", "https://github.com/example/repo.git")

  def visibility(value)
    remote
    world.fake_command("gh", replies: { "repo view" => %({"visibility":"#{value}"}) })
  end

  def fake_stack(names, visibility: "PRIVATE")
    branches = names.map { { "name" => it, "isMerged" => false } }
    reply = JSON.generate("trunk" => "main", "currentBranch" => names.last, "branches" => branches)
    replies = { "stack view" => reply }
    replies["repo view"] = %({"visibility":"#{visibility}"}) if visibility
    remote
    world.fake_command("gh", replies:)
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

  def gate_problems
    script = 'require ARGV[0]; puts Confidential::Scan.new(ARGV[1]).call("files", File.join(ARGV[1], "doc.md")).problems'
    scan = File.join(DOTFILES, "harness/guardrails/confidential/scan")
    result = world.run([RbConfig.ruby, "-e", script, scan, repo], env: env)
    expect(result.stderr).to be_empty
    result.stdout.lines(chomp: true)
  end

  def env(extra = {})
    { "TMPDIR" => world.root, "CONFIDENTIAL_WORDS" => world.path("words") }.merge(extra)
  end

  def without_gitleaks
    { "HOME" => world.root, "PATH" => [world.path("bin"), File.dirname(RbConfig.ruby), "/usr/bin", "/bin"].join(":") }
  end

  def hook(command, cwd: repo, extra_env: {})
    input = { cwd:, tool_input: { command: } }.to_json
    world.run_ruby(HOOK, "confidential", input:, env: env(extra_env))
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
      expect(reason(result)).to include(Confidential::HookCli::SECRET_ADVICE, "config.rb:2")
      expect(reason(result)).not_to include(KEY)
    end
  end

  requirement "git commit を打つと、confidential は、打ち方に関わらず、ステージした変更とまだの変更の両方を調べる" do
    it "ステージしていない追跡ファイルの変更を調べる" do
      commit("config.rb", "TOKEN = nil\n")
      world.write("repo/config.rb", "TOKEN = \"#{KEY}\"\n")
      ["git commit -m x", "git commit -am x", "git commit config.rb -m x"].each do |command|
        expect(reason(hook(command))).to include("config.rb:1")
      end
      world.git(repo, "add", "config.rb")
      expect(reason(hook("git commit -m y")).scan("config.rb:1").size).to eq 1
    end

    it "ステージした後に手元で消した鍵も調べる" do
      commit("config.rb", "TOKEN = nil\n")
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      world.write("repo/config.rb", "TOKEN = nil\n")
      expect(reason(hook("git commit -m x"))).to include("config.rb:1")
    end
  end

  requirement "git add と git commit をつなぐと、confidential は、add の引数に関わらず、新しいファイルも全部調べる" do
    it "別のフォルダから打っても、ファイルと行を示す" do
      commit("config.rb", "TOKEN = nil\n")
      world.write("repo/sub/key.rb", "TOKEN = \"#{KEY}\"\n")
      expect(reason(hook("git -C repo add config.rb && git -C repo commit -m x", cwd: world.root))).to include("sub/key.rb:1")
      expect(reason(hook("cd repo/sub && git stage . && git commit -m x", cwd: world.root))).to include("sub/key.rb:1")
    end

    it ".gitignore にあるファイルは調べない" do
      commit(".gitignore", "key.rb\n")
      world.write("repo/key.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git add . && git commit -m x"))).to eq :pass
    end
  end

  requirement "git add をつながない git commit では、confidential は、追跡していない新しいファイルを調べない" do
    it "調べない" do
      commit("config.rb", "TOKEN = nil\n")
      world.write("repo/key.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git commit -am x"))).to eq :pass
    end
  end

  requirement "最初のコミットの前は、confidential は、ステージした変更と、add をつないだ時の新しいファイルを調べる" do
    it "調べる" do
      world.write("repo/key.rb", "TOKEN = \"#{KEY}\"\n")
      expect(reason(hook("git add . && git commit -m x"))).to include("key.rb:1")
      stage("key.rb", "TOKEN = \"#{KEY}\"\n")
      expect(reason(hook("git commit key.rb -m x"))).to include("key.rb:1")
    end
  end

  requirement "git commit の前に別の語や記号があっても、confidential は、ステージした差分を調べる" do
    it "調べる" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      commands = ["ls ; git commit -m x", "GIT_AUTHOR_NAME=x git commit -m x", "(git commit -m x)",
                  "cat <<EOF > memo.md\nnotes\nEOF\ngit commit -m x", "git commit -m 'it"]
      expect(commands.map { |command| verdict(hook(command)) }).to all(eq :deny)
    end
  end

  requirement "別のフォルダから git -C や cd で打っても、confidential は、打つ先のリポジトリを調べる" do
    it "調べる" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git -C repo commit -m x", cwd: world.root))).to eq :deny
      expect(verdict(hook("cd repo && git add . && git commit -m x", cwd: world.root))).to eq :deny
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
      expect(verdict(hook("gh stack push"))).to eq :deny
      fake_stack(%w[gone main])
      expect(verdict(hook("gh stack push"))).to eq :deny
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

  requirement "gh stack link を打つと、confidential は、引数のブランチのコミットを調べる" do
    it "スタックに載っていないブランチも、番号や URL や値を取るオプションと混ぜても調べる" do
      with_upstream
      feature_with_key
      commands = ["gh stack link a feature", "gh stack link 7 48 feature", "gh stack link --base main --open feature 12",
                  "gh stack link https://github.com/example/repo/pull/1 feature"]
      world.git(repo, "branch", "a")
      expect(commands.map { verdict(hook(it)) }).to all(eq :deny)
    end

    it "引数に無いブランチ、PR の番号、URL、--base の値では止めない" do
      with_upstream
      feature_with_key
      world.git(repo, "branch", "a")
      commands = ["gh stack link 41 42", "gh stack link https://github.com/example/repo/pull/1 https://github.com/example/repo/pull/2",
                  "gh stack link a 12", "gh stack link --base feature a 12", "gh stack link --base=feature a 12"]
      expect(commands.map { verdict(hook(it)) }).to all(eq :pass)
    end

    it "番号と同じ名前のブランチは調べる" do
      with_upstream
      world.git(repo, "switch", "-q", "-c", "42")
      commit("key.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("gh stack link 41 42"))).to eq :deny
    end

    it "名前を読めない引数があるときは、手元の全部のブランチを調べる" do
      with_upstream
      feature_with_key
      commands = ["gh stack link $BRANCH 12", "gh stack link $(git branch --show-current) 12", "git branch new feature && gh stack link new 12"]
      expect(commands.map { verdict(hook(it)) }).to all(eq :deny)
    end

    it "--remote か、最初のブランチの送り先の追跡ブランチで範囲を決める" do
      with_upstream
      feature_with_key
      world.git(world.folder("fork.git"), "init", "-q", "--bare", "-b", "main")
      world.git(repo, "remote", "add", "fork", world.path("fork.git"))
      world.git(repo, "push", "-q", "fork", "feature")
      expect(verdict(hook("gh stack link feature 12"))).to eq :deny
      expect(verdict(hook("gh stack link --remote fork feature 12"))).to eq :pass
      world.git(repo, "config", "branch.feature.pushRemote", "fork")
      expect(verdict(hook("gh stack link feature 12"))).to eq :pass
    end

    it "送る物を変える命令の後につなぐと、止める" do
      with_upstream
      expect(reason(hook("git commit -m x && gh stack link a b"))).to include("separate command")
    end
  end

  requirement "gh stack の送る・マージ・取り消しの命令には、confidential は、調べるだけでなく、設定の ask で毎回確認を出させる" do
    let(:permissions) { JSON.parse(File.read(File.join(DOTFILES, "claude/.claude/settings.json")))["permissions"] }

    def matching(list, command)
      permissions[list].grep(/\ABash\((.*)\)\z/) { $1 }.select { File.fnmatch?(it, command) || it == "#{command} *" }
    end

    it "引数の無い形も有る形も ask に当たり、allow に当たらない" do
      commands = %w[push submit sync link merge unstack delete].flat_map { ["gh stack #{it}", "gh stack #{it} --remote x"] }
      expect(commands.reject { matching("ask", it).any? }).to be_empty
      expect(commands.select { matching("allow", it).any? }).to be_empty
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
      expect(verdict(hook("git commit -m x"))).to eq :deny
      expect(verdict(hook("git commit -m y"))).to eq :deny
      expect(world.calls("gh").size).to eq 1
    end
  end

  requirement "git commit で公開かどうか分からないとき、confidential は、社内の語を調べずに、知らせて通す" do
    it "知らせて通す" do
      remote
      world.fake_command("gh", exit_code: 1)
      words
      stage("doc.md", "概要\n#{WORD}の設計\n")
      expect(verdict(hook("git commit -m x"))).to eq :notify
    end
  end

  requirement "社内の語の一覧があり、公開かどうか分からないと、confidential は、gate check の検査を理由を出して不合格にする" do
    it "不合格になる" do
      words
      world.fake_command("gh", exit_code: 1)
      remote
      expect(gate_problems).to include(a_string_including("cannot tell whether the repository is public"))
    end
  end

  requirement "リモートの無いリポジトリでは、confidential は、公開でないとして、社内の語を調べずに通す" do
    it "gh を呼ばずに通す" do
      words
      world.fake_command("gh", exit_code: 1)
      stage("doc.md", "#{WORD}の設計\n")
      expect(gate_problems).to be_empty
      expect(verdict(hook("git commit -m x"))).to eq :pass
      expect(world.calls("gh")).to be_empty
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

  requirement "git commit では、gitleaks が無いとき、confidential は、鍵を調べなかった理由を出して、止めない" do
    it "止めない" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      result = hook("git commit -m x", extra_env: without_gitleaks)
      expect(verdict(result)).to eq :notify
    end
  end

  requirement "git commit では、gitleaks が失敗すると、confidential は、鍵を調べなかった理由を出して、止めない" do
    it "止めない" do
      stage("config.rb", "TOKEN = \"#{KEY}\"\n")
      world.fake_command("gitleaks", exit_code: 2, then_ruby: "warn \"gitleaks-broke\"")
      result = hook("git commit -m x")
      expect(verdict(result)).to eq :notify
      expect(result.json["systemMessage"]).to include("gitleaks-broke")
    end
  end

  requirement "gitleaks が無いか失敗すると、confidential は、git push と gh stack の送る命令を、理由を出して止める" do
    it "gitleaks が無いとき" do
      with_upstream
      results = ["git push", "gh stack push"].map { hook(it, extra_env: without_gitleaks) }
      expect(results.map { verdict(it) }).to eq %i[deny deny]
      expect(results.map { reason(it) }).to all(include("gitleaks is not installed"))
    end

    it "gitleaks が失敗したとき" do
      with_upstream
      world.fake_command("gh", exit_code: 1)
      world.fake_command("gitleaks", exit_code: 2, then_ruby: "warn \"gitleaks-broke\"")
      results = ["git push", "gh stack push"].map { hook(it) }
      expect(results.map { verdict(it) }).to eq %i[deny deny]
      expect(results.map { reason(it) }).to all(include("gitleaks-broke"))
    end
  end

  requirement "社内の語の一覧があり公開かどうか分からないとき、confidential は、git push と gh stack の送る命令を、理由を出して止める" do
    it "git push を止める" do
      words
      remote
      world.fake_command("gh", exit_code: 1)
      with_upstream
      result = hook("git push")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("cannot tell whether the repository is public")
    end

    it "gh stack の送る命令を止める" do
      words
      with_upstream
      world.git(repo, "switch", "-q", "-c", "a")
      commit("clean.rb", "x = 1\n")
      fake_stack(%w[a], visibility: nil)
      result = hook("gh stack push")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("cannot tell whether the repository is public")
    end
  end

  requirement "調べられない push を止めるとき、confidential は、見つかったとは書かず、直すことを1つ書く" do
    it "鍵の検査と社内の語の検査のどちらも、見つかったとは書かない" do
      with_upstream
      missing = hook("git push", extra_env: without_gitleaks)
      expect(verdict(missing)).to eq :deny
      expect(reason(missing)).not_to include("Possible secrets", "Internal words", "finding")
      expect(reason(missing)).to include("Make gitleaks succeed", "mise use -g gitleaks")

      words
      remote
      world.fake_command("gh", exit_code: 1)
      unclear = hook("git push")
      expect(verdict(unclear)).to eq :deny
      expect(reason(unclear)).not_to include("Possible secrets", "Internal words", "finding")
      expect(reason(unclear)).to include("gh repo view --json visibility", "gh auth login")
    end
  end

  requirement "非公開のリポジトリか社内の語の一覧が無いとき、confidential は、push を通す" do
    it "語の一覧が無ければ、公開かどうかが分からなくても通す" do
      with_upstream
      remote
      world.fake_command("gh", exit_code: 1)
      expect(verdict(hook("git push"))).to eq :pass
      expect(world.calls("gh")).to be_empty
    end

    it "非公開のリポジトリなら、社内の語を調べずに通す" do
      with_upstream
      visibility("PRIVATE")
      words
      commit("doc.md", "#{WORD}の設計\n")
      expect(verdict(hook("git push"))).to eq :pass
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
end
