require "minitest/autorun"
require_relative "../support/bin_tool_sandbox"

describe "claude-go" do
  let(:sandbox) { BinToolSandbox.new }
  after { sandbox.cleanup }

  def run_claude_go(*args, env: {})
    sandbox.run([File.join(BinToolSandbox::BIN, "claude-go"), *args], env: { "OPENCODE_GO_KEY" => nil }.merge(env), chdir: sandbox.work_dir)
  end

  def show_env_on_claude
    sandbox.fake_command("claude", then_ruby: <<~'RUBY')
      puts ENV.values_at("ANTHROPIC_BASE_URL", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_DEFAULT_OPUS_MODEL",
                         "ANTHROPIC_DEFAULT_SONNET_MODEL", "ANTHROPIC_DEFAULT_HAIKU_MODEL", "CLAUDE_GO").map { it.to_s }.join("|")
    RUBY
  end

  def fake_keychain(reply, exit_code: 0)
    sandbox.fake_command("security", replies: { "find-generic-password -a #{ENV.fetch("USER")} -s OPENCODE_GO_KEY -w" => reply }, exit_code:)
  end

  it "$OPENCODE_GO_KEY を ANTHROPIC_AUTH_TOKEN にして、Go の環境変数と既定の --model sonnet で claude を起動する" do
    show_env_on_claude
    result = run_claude_go("--permission-mode", "auto", "作業A", env: { "OPENCODE_GO_KEY" => "env-key" })

    assert_equal 0, result.exit_code, result.output
    assert_equal "https://opencode.ai/inference/go|env-key|glm-5.3|deepseek-v4.1-flash|hy4-flash|1\n", result.stdout
    assert_equal [["--model", "sonnet", "--permission-mode", "auto", "作業A"]], sandbox.calls("claude")
    assert_empty sandbox.calls("security")
  end

  it "環境変数が無ければ、Keychain の OPENCODE_GO_KEY を読んで ANTHROPIC_AUTH_TOKEN にする" do
    show_env_on_claude
    fake_keychain("keychain-key\n")
    result = run_claude_go

    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "|keychain-key|"
    assert_equal [["find-generic-password", "-a", ENV.fetch("USER"), "-s", "OPENCODE_GO_KEY", "-w"]], sandbox.calls("security")
  end

  it "--model か --model= を渡すと既定の --model sonnet を付けず、ほかの引数（--help も）もそのまま claude に渡す" do
    show_env_on_claude
    run_claude_go("--permission-mode", "auto", "--model", "opus", "作業A", env: { "OPENCODE_GO_KEY" => "env-key" })
    run_claude_go("--model=opus", "--help", env: { "OPENCODE_GO_KEY" => "env-key" })

    assert_equal [["--permission-mode", "auto", "--model", "opus", "作業A"], ["--model=opus", "--help"]], sandbox.calls("claude")
  end

  it "$OPENCODE_GO_KEY が空文字なら、Keychain に切り替える" do
    show_env_on_claude
    fake_keychain("keychain-key\n")
    result = run_claude_go(env: { "OPENCODE_GO_KEY" => "" })

    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "|keychain-key|"
  end

  it "Keychain が失敗するとき、中身が空のとき、security が無いときは、理由を出して 1 で終わり、claude を起動しない" do
    show_env_on_claude
    [-> { fake_keychain("", exit_code: 44); {} },
     -> { fake_keychain("\n"); {} },
     -> { { "PATH" => sandbox.folder("no-commands") } }].each do |setup|
      result = run_claude_go(env: setup.call)

      assert_equal 1, result.exit_code
      assert_match(/\Aclaude-go: no key: /, result.stderr)
    end
    assert_empty sandbox.calls("claude")
  end
end
