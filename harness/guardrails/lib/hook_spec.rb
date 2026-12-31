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

  requirement "hook は、Bash の許可の確認が出る直前に away が呼ばれるように、設定に登録されている" do
    it "PermissionRequest の Bash に登録がある" do
      expect(hook_commands("PermissionRequest", "Bash")).to include("~/.dotfiles/harness/guardrails/hook away")
    end
  end

  requirement "hook は、壊れた入力や部品の処理の失敗で、操作の前に見る部品なら操作を止め、ほかは止めずに終わる" do
    it "終わる" do
      part_errors = {
        "command" => '{"tool_input":1}',
        "commit" => '{"tool_input":1}',
        "confidential" => '{"tool_input":1}',
        "reply" => "{}"
      }
      %w[command commit confidential reply].each do |part|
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
  requirement "hook は、操作を止めない部品のファイルが読み込めないと、部品の名前を出して止めずに終わる" do
    it "止めない" do
      %w[reply away].each do |part|
        ["class Broken\n", nil].each do |text|
          result = broken_hook("#{part}/cli.rb", part, text:)
          expect(result.exit_code).to eq 1
          expect(result.stderr).to include("#{part}/hook:")
        end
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
          loose = broken_hook(file, "reply", text:)
          expect(loose.exit_code).to eq 1
          expect(loose.stderr).to include("reply/hook:")
        end
      end
    end
  end
end
