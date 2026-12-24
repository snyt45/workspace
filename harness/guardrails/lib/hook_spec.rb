require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "hook_cli"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def hook(*args, input: "{}")
    sandbox.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), *args, input:)
  end

  def broken_hook(file, *args, input: "{}", text: "class Broken\n")
    copy = Dir.mktmpdir("broken-", sandbox.root)
    FileUtils.cp_r(File.join(Sandbox::DOTFILES, "harness/guardrails"), copy)
    folder = File.join(copy, "guardrails")
    text ? File.write(File.join(folder, file), text) : File.delete(File.join(folder, file))
    sandbox.run_ruby(File.join(folder, "hook"), *args, input:)
  end

  def hook_commands(event, matcher = nil)
    groups = JSON.parse(File.read(File.join(Sandbox::DOTFILES, "claude/.claude/settings.json"))).fetch("hooks").fetch(event)
    groups = groups.select { it["matcher"] == matcher } if matcher
    groups.flat_map { it.fetch("hooks") }.map { it["command"] }
  end

  requirement "hook は、名前の無い呼び出しや知らない部品の名前で、理由を標準エラーに出して失敗で終わる" do
    it "終わる" do
      missing = hook
      expect(missing.exit_code).not_to eq 0
      expect(missing.stderr).to include("usage: hook <part>")
      expect(missing.stdout).to eq ""

      unknown = hook("bogus")
      expect(unknown.exit_code).not_to eq 0
      expect(unknown.stderr).to include("unknown part: bogus")
      expect(unknown.stdout).to eq ""
    end
  end

  requirement "hook は、部品の名前を付けた --help で、部品ごとの使い方を出す" do
    it "出す" do
      expect(hook("-h").stdout).to eq hook("--help").stdout
      expect(hook("--help").stdout).to include("usage: hook <部品>")
      expect(Guardrails::HookCli::PARTS.keys).to eq %w[command commit comment confidential reply read-before-write report-files]
      expect(hook("--help").stdout).to include("部品: #{Guardrails::HookCli::PARTS.keys.join(' ')}")
      %w[command commit comment confidential reply read-before-write report-files].each do |part|
        result = hook(part, "--help")
        expect(result.exit_code).to eq 0
        expect(result.stdout).to start_with("hook - guardrails/#{part} ")
        expect(result.stdout.lines.size).to eq 1
        expect(result.stderr).to eq ""
        expect(hook(part, "-h").stdout).to eq result.stdout
      end
    end
  end

  requirement "hook は、壊れた入力や部品の処理の失敗で、操作の前に見る部品なら操作を止め、ほかは止めずに終わる" do
    it "終わる" do
      part_errors = {
        "command" => '{"tool_input":1}',
        "commit" => '{"tool_input":1}',
        "comment" => '{"tool_name":"Other","tool_input":{"foo":"bar"}}',
        "confidential" => '{"tool_input":1}',
        "reply" => "{}",
        "read-before-write" => '{"tool_name":"Edit","tool_input":1}',
        "report-files" => '{"tool_name":"Bash","tool_input":1}'
      }
      %w[command commit comment confidential reply read-before-write report-files].each do |part|
        ["JSON ではない", part_errors.fetch(part)].each do |input|
          result = hook(part, input:)
          expect(result.exit_code).to eq(%w[command commit confidential].include?(part) ? 2 : 1)
          expect(result.stderr).to match(/\A#{Regexp.escape(part)}\/hook: [^\n]+\n\z/)
          expect(result.stderr).not_to include("from ", "(TypeError)", "(JSON::ParserError)")
          expect(result.stdout).to eq ""
        end
      end
    end
  end

  requirement "hook は、操作の前に動く部品のファイルが読み込めないと、部品の名前を出して止める" do
    it "止める" do
      ["class Broken\n", nil].each do |text|
        result = broken_hook("command/cli.rb", "command", text:)
        expect(result.exit_code).to eq 2
        expect(result.stderr).to include("command/hook:")
      end
    end
  end

  requirement "hook は、操作の後に動く部品のファイルが読み込めないと、部品の名前を出して止めずに終わる" do
    it "止めない" do
      ["class Broken\n", nil].each do |text|
        result = broken_hook("reply/cli.rb", "reply", text:)
        expect(result.exit_code).to eq 1
        expect(result.stderr).to include("reply/hook:")
      end
    end
  end

  requirement "hook は、共通のファイルが読み込めないと、部品の名前を出し、止める部品は止めてほかは止めずに終わる" do
    it "終わる" do
      %w[lib/hook_cli.rb lib/result.rb].each do |file|
        ["class Broken\n", nil].each do |text|
          stop = broken_hook(file, "command", text:)
          expect(stop.exit_code).to eq 2
          expect(stop.stderr).to include("command/hook:")
          loose = broken_hook(file, "comment", text:)
          expect(loose.exit_code).to eq 1
          expect(loose.stderr).to include("comment/hook:")
        end
      end
    end
  end

  requirement "report-files が失敗した場合、hook は、報告を止めずに失敗を表示する" do
    it "止めない" do
      ["class Broken\n", nil].each do |text|
        result = broken_hook("report-files/cli.rb", "report-files", text:)
        expect(result.exit_code).to eq 1
        expect(result.stderr).to include("report-files/hook:")
        expect(result.stdout).to eq ""
      end
    end
  end

  requirement "hook は、report-files を settings.json に登録しない" do
    it "登録しない" do
      settings = File.read(File.join(Sandbox::DOTFILES, "claude/.claude/settings.json"))
      expect(settings).not_to include("report-files")
    end
  end

  requirement "hook は、settings.json に、今と同じ出来事と matcher で部品ごとに1行ずつ登録される" do
    it "登録される" do
      prefix = "~/.dotfiles/harness/guardrails/hook"
      expect(hook_commands("Stop").count("#{prefix} reply")).to eq 1
      %w[command confidential commit].each do |part|
        expect(hook_commands("PreToolUse", "Bash").count("#{prefix} #{part}")).to eq 1
      end
      expect(hook_commands("PostToolUse", "Edit|Write").count("#{prefix} comment")).to eq 1
      expect(hook_commands("PreToolUse", "Edit|Write").count("#{prefix} read-before-write")).to eq 1
    end
  end
end
