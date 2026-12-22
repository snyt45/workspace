require "json"
require "shellwords"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "ask_ai"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  let(:fake_ai) do
    script = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
      require "json"
      STDIN.read
      keys = %w[ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL CLAUDE_GO]
      puts JSON.generate("structured_output" => { "present" => keys.select { ENV.key?(it) }.sort, "kept" => ENV["KEEP_ME"] })
    RUBY
    sandbox.write("bin/fake-ai", script, executable: true)
  end

  let(:go_env) do
    { "ANTHROPIC_BASE_URL" => "https://opencode.ai/inference/go", "ANTHROPIC_AUTH_TOKEN" => "token",
      "ANTHROPIC_DEFAULT_SONNET_MODEL" => "deepseek-v4.1-flash", "ANTHROPIC_DEFAULT_OPUS_MODEL" => "o",
      "ANTHROPIC_DEFAULT_HAIKU_MODEL" => "h", "CLAUDE_GO" => "1", "KEEP_ME" => "yes" }
  end

  around do |example|
    saved = go_env.keys.to_h { [it, ENV[it]] }
    go_env.each { |key, value| ENV[key] = value }
    example.run
  ensure
    saved&.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  requirement "ask_ai は、Go に向ける環境変数を AI のコマンドに渡さず、ほかの環境変数は渡す" do
    it "渡さない" do
      answer = AskAi.call("x", seconds: 10, command: fake_ai)
      expect(answer).to eq("present" => [], "kept" => "yes")
    end
  end

  def envelope(**fields) = JSON.generate({ type: "result", subtype: "success", is_error: false, result: "" }.merge(fields))

  def ask(stdout:, stderr: "", exit_code: 0, on_spending: nil)
    script = "#!/bin/sh\ncat > /dev/null\nprintf '%s' #{Shellwords.escape(stdout)}\nprintf '%s' #{Shellwords.escape(stderr)} >&2\nexit #{exit_code}\n"
    AskAi.call("問い", seconds: 10, command: sandbox.write("bin/ai", script, executable: true), on_spending:)
  end

  requirement "ask_ai は、claude が失敗して標準エラーが空なら、標準出力の result の1行目を理由にする" do
    it "理由にする" do
      limit = envelope(is_error: true, result: "usage limit reached\nresets 3pm")
      expect { ask(stdout: limit, exit_code: 1) }.to raise_error(AskAi::Error, /: usage limit reached\z/)
      expect { ask(stdout: limit, stderr: "boom\n", exit_code: 1) }.to raise_error(AskAi::Error, /: boom\z/)
    end
  end

  requirement "ask_ai は、包みに structured_output が無い答えを、理由を出してエラーにする" do
    it "エラーにする" do
      expect { ask(stdout: envelope(result: "declined")) }.to raise_error(AskAi::Error, "AI gave no structured answer: declined")
      expect(ask(stdout: envelope(structured_output: { answer: "ok" }))).to eq("answer" => "ok")
    end
  end

  requirement "ask_ai は、claude が包みに書いた使用量を、呼び出しが失敗しても on_spending に渡す" do
    it "渡す" do
      spent = { "modelUsage" => { "claude-sonnet-5-5" => { "outputTokens" => 12 } }, "total_cost_usd" => 0.01, "duration_ms" => 900 }
      given = []
      ask(stdout: envelope(structured_output: { answer: "ok" }, **spent.transform_keys(&:to_sym)), on_spending: ->(spending) { given << spending })
      expect { ask(stdout: envelope(**spent.transform_keys(&:to_sym)), exit_code: 1, on_spending: ->(spending) { given << spending }) }.to raise_error(AskAi::Error)
      expect(given).to eq [spent, spent]
    end
  end
end
