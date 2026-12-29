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

end
