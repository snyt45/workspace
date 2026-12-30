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
  end

  requirement "git add と git commit をつなぐと、confidential は、add の引数に関わらず、新しいファイルも全部調べる" do
    it "別のフォルダから打っても、ファイルと行を示す" do
      commit("config.rb", "TOKEN = nil\n")
      world.write("repo/sub/key.rb", "TOKEN = \"#{KEY}\"\n")
      expect(reason(hook("git -C repo add config.rb && git -C repo commit -m x", cwd: world.root))).to include("sub/key.rb:1")
      expect(reason(hook("cd repo/sub && git stage . && git commit -m x", cwd: world.root))).to include("sub/key.rb:1")
    end
  end
  requirement "git push を打つと、confidential は、送る元のコミットのうち追跡ブランチに無いものを調べる" do
    it "上流との差にあるコミットの鍵を調べる" do
      with_upstream
      expect(verdict(hook("git push"))).to eq :pass
      commit("config.rb", "TOKEN = \"#{KEY}\"\n")
      expect(verdict(hook("git push"))).to eq :deny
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
  end
  requirement "git push で追跡ブランチが無いか送る元を読めないとき、confidential は、送る元からたどれるか手元全部のコミットを調べる" do
    it "送る元を git の版として読めないときは、手元の全部のブランチとタグを調べる" do
      with_upstream
      feature_with_key
      expect(verdict(hook("git push origin $BRANCH"))).to eq :deny
    end
  end
  requirement "touched_tables.yml の files: の行のハッシュが、送るコミットでのパスのハッシュと同じだと、confidential は、鍵と見ずに通す" do
    let(:list) { "app/permissions/touched_tables.yml" }
    let(:source) { "app/controllers/api/v2/staff/user_token_controller.rb" }
    let(:hash) { world.git(repo, "rev-parse", "HEAD:#{source}").strip }
    let(:other_hash) { "ea587b8e2477f661a3d4b74b6787bc6f1f601384" }

    before do
      with_upstream
      commit(source, "class UserTokenController; end\n")
    end

    it "同じハッシュの行だけなら通す" do
      commit(list, "files:\n  #{source}: #{hash}\n")
      expect(verdict(hook("git push"))).to eq :pass
    end
    it "同じでないハッシュの行だけを止める" do
      commit(list, "files:\n  #{source}: #{hash}\n  #{source}: #{other_hash}\n")
      result = hook("git push")
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("#{list}:3")
      expect(reason(result)).not_to include("#{list}:2")
    end
    it "files: の下でない行と、ほかのファイルは止める" do
      commit(list, "tables:\n  #{source}: #{hash}\n")
      commit("other.yml", "files:\n  #{source}: #{hash}\n")
      expect(reason(hook("git push"))).to include("#{list}:2", "other.yml:2")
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
  end
  requirement "送る物を変える命令の後に送る命令をつなぐと、confidential は、鍵が無くても止める" do
    it "git push も gh stack push も止め、分けて打つように伝える" do
      with_upstream
      results = ["git add . && git commit -m x && git push", "git commit -am x; gh stack push"].map { hook(it) }
      expect(results.map { verdict(it) }).to eq %i[deny deny]
      expect(results.map { reason(it) }).to all(include("separate command"))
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
  end
  requirement "gitleaks が無いか失敗すると、confidential は、git push と gh stack の送る命令を、理由を出して止める" do
    it "gitleaks が無いとき" do
      with_upstream
      results = ["git push", "gh stack push"].map { hook(it, extra_env: without_gitleaks) }
      expect(results.map { verdict(it) }).to eq %i[deny deny]
      expect(results.map { reason(it) }).to all(include("gitleaks is not installed"))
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
  end
  requirement "非公開のリポジトリか社内の語の一覧が無いとき、confidential は、push を通す" do
    it "非公開のリポジトリなら、社内の語を調べずに通す" do
      with_upstream
      visibility("PRIVATE")
      words
      commit("doc.md", "#{WORD}の設計\n")
      expect(verdict(hook("git push"))).to eq :pass
    end
  end
end
