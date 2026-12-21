require "json"
require_relative "../../test/sandbox"

class PeekAgentSandbox < Sandbox
  PEEK_AGENT = File.join(DOTFILES, "harness/tools/peek-agent/peek-agent")

  def peek_agent(*args, env: {}) = run([PEEK_AGENT, *args], env:)
  def label_calls = calls("hc").select { it.first == "label" }

  def hc_hangs_up_on_attach(address, label_name)
    terminal = { "address" => address, "agent" => "claude-code", "state" => "live", "where" => "app / lead" }
    replies = { "ls" => { "terminals" => [terminal] }.to_json, "get #{address}" => { "labels" => { "name" => label_name } }.to_json }
    fake_command("hc", replies:, then_ruby: 'if ARGV.first == "attach" then Process.kill("HUP", Process.ppid); sleep 0.5 end')
  end
end
