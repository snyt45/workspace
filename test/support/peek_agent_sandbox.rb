require "json"
require_relative "sandbox"

class PeekAgentSandbox < Sandbox
  PEEK_AGENT = File.join(DOTFILES, "harness/tools/peek-agent/peek-agent")

  def initialize
    super
    fzf_is_closed
    fake_nvim
  end

  def peek_agent(*args, env: {}) = run([PEEK_AGENT, *args], env:)
  def hc_calls = calls("hc")
  def attach_calls = hc_calls.select { it.first == "attach" }
  def read_calls = hc_calls.select { it.first == "read" }

  # 例: terminal("t1", where: "app / lead", label_name: "wren", status: "done", title: "T")
  def terminal(address, where: nil, name: nil, label_name: nil, status: nil, title: nil, state: "live", agent: "claude-code", status_ms: nil, message: nil)
    summary = { "address" => address, "agent" => agent, "state" => state, "where" => where, "name" => name, "status" => status }.compact
    detail = { "labels" => { "name" => label_name }.compact, "title" => title, "status_ms" => status_ms, "status" => { "state" => status, "msg" => message }.compact }.compact
    [summary, detail]
  end

  def hc_knows(*terminals, screen: "", then_ruby: "")
    replies = { "ls" => { "terminals" => terminals.map(&:first) }.to_json, "read" => screen }
    terminals.each { |summary, detail| replies["get #{summary['address']}"] = detail.to_json }
    fake_command("hc", replies:, then_ruby:)
  end

  def label_calls = hc_calls.select { it.first == "label" }

  # attach の最中にペインが閉じられたときのように、peek-agent に SIGHUP を送る
  def hc_hangs_up_on_attach(*terminals)
    hc_knows(*terminals, then_ruby: 'if ARGV.first == "attach" then Process.kill("HUP", Process.ppid); sleep 0.5 end')
  end

  def hc_fails = fake_command("hc", exit_code: 1)
  def fzf_picks(text) = fake_command("fzf", reads_input: true, picks: text)
  def fzf_is_closed = fake_command("fzf", reads_input: true)
  def menu = input("fzf").lines(chomp: true)
  def plain_menu = menu.map { it.gsub(/\e\[[\d;]*m/, "") }

  def preview_of(screen, lines: 100)
    hc_knows(terminal("t1", where: "app / lead", label_name: "wren"), screen:)
    peek_agent
    command = fzf_options.find { it.start_with?("--preview=") }.delete_prefix("--preview=").sub("{2}", "t1")
    run(["sh", "-c", command], env: { "FZF_PREVIEW_LINES" => lines.to_s }).stdout
  end
  def fzf_options = calls("fzf").first

  def nvim_calls = calls("nvim")
  def nvim_saw = File.exist?(path("nvim.saw")) ? read("nvim.saw") : nil

  private

  # nvim が開いた file の中身を写しておく（peek-agent は終わると file を消す）
  def fake_nvim
    fake_command("nvim", then_ruby: %(File.write(#{path("nvim.saw").inspect}, File.read(ARGV.last))))
  end
end
