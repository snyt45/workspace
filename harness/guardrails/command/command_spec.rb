require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  GUARDRAILS = File.join(Sandbox::DOTFILES, "harness/guardrails")
  COPIED = %w[hook lib/hook_cli.rb lib/result.rb command/cli.rb command/wide_rm.rb]
  WORDS = "example-production-cluster"

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    COPIED.each { |file| sandbox.write(file, File.read(File.join(GUARDRAILS, file))) }
    sandbox.write("command/production-words", "#{WORDS}\n")
  end

  def judge(command)
    result = sandbox.run_ruby(sandbox.path("hook"), "command", input: { tool_input: { command: } }.to_json)
    [result.exit_code, result.stderr]
  end

  requirement "production-words に語が1つも無いと、command は、すべての Bash を止める" do
    it "止める" do
      expected = sandbox.path("command", File.basename(Command::Cli::WORDS_FILE))
      File.delete(sandbox.path("command/production-words"))
      missing = judge("ls")
      sandbox.write("command/production-words", "# comments only\n")
      commented = judge("ls")
      expect([missing.first, commented.first]).to all(eq 2)
      expect([missing.last, commented.last]).to all(include(expected))
    end
  end

  requirement "production-words の語をコマンドが含むと、command は、止める" do
    it "止める" do
      code, reason = judge("kubectl --context #{WORDS} get pods")
      expect([code, reason.include?(WORDS)]).to eq [2, true]
      expect(judge("kubectl --context example-staging-cluster get pods")).to eq [0, ""]
    end
  end

  requirement "クラスタやインフラや道具をまとめて変えるコマンドだと、command は、止める" do
    it "止める" do
      infra = judge("kubectl apply -f app.yaml")
      bulk = judge("brew bundle --file=Brewfile")
      expect([infra.first, bulk.first]).to all(eq 2)
      expect(infra.last).to include(Command::Cli::BY_USER)
      expect(bulk.last).to include(Command::Cli::BULK_BY_USER)
      expect(judge("kubectl get configmaps")).to eq [0, ""]
    end
  end

  requirement "rm が引用符・行継続・リダイレクト・バックスラッシュの中にあっても、command は、止める" do
    it "止める" do
      commands = ["\\rm -rf /", "sh -c 'rm -rf $DIR/*'", "rm -rf \\\n~", "rm -rf *>/dev/null"]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "rm や find の削除の対象が広すぎると、command は、止める" do
    it "止める" do
      commands = ["rm -rf /", "rm -rf ~", "rm -rf *", 'rm -rf "$DIR"/', "rm -rf --no-preserve-root /tmp/x", "find / -name '*.log' -delete"]
      expect(commands.map { judge(it).first }).to all(eq 2)
      expect(judge("find / -name '*.log'")).to eq [0, ""]
      expect(judge("find . -name '*.log' -delete")).to eq [0, ""]
    end
  end

  requirement "rm の対象が特定の物か、rm の区切りの後の広い対象なら、command は、止めない" do
    it "通す" do
      passing = ["rm -rf ./build", "rm -rf /tmp/x", "rm -rf ~/work/app/tmp", "rm -f *.log", 'rm -rf "$DIR"', "rm -rf $(pwd)build/", "rm a.txt && ls .", "git rm a.txt; ls /", "echo /"]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
    end
  end

  requirement "止めるコマンドが行の途中や2行目にあっても、command は、止める" do
    it "止める" do
      commands = ["true;terraform apply", "echo ok|./deploy.sh --apply", "echo ok\nkubectl config use-context foo"]
      expect(commands.map { judge(it).first }).to all(eq 2)
    end
  end

  requirement "止める対象と名前が似ているだけのコマンドだと、command は、止めない" do
    it "通す" do
      passing = ["kubectl-config view", "terraform applyx", "mise run setup-hooks", "echo x--apply"]
      expect(passing.map { judge(it) }).to all(eq [0, ""])
    end
  end
end
