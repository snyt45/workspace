require "fileutils"
require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

class PeekAgentWorld < Sandbox
  PEEK_AGENT = File.join(DOTFILES, "harness/tools/peek-agent/peek-agent")

  def initialize(terminals:, picked: nil, hc_then: "")
    super()
    FileUtils.ln_s(PEEK_AGENT, path("bin/peek-agent"))
    fake_command("hc", replies: replies_for(terminals), then_ruby: hc_then)
    fake_command("fzf", reads_input: true, picks: picked)
  end

  def peek_agent(*args, env: {}) = run([PEEK_AGENT, *args], env: { "HC_TERMINAL_ID" => nil }.merge(env))

  def picker_rows = input("fzf").lines(chomp: true).map { it.gsub(/\e\[[\d;]*m/, "") }

  def hc_calls(name) = calls("hc").select { it.first == name }

  private

  def replies_for(terminals)
    replies = { "ls --json" => { terminals: terminals.map { it.slice("address", "agent", "state", "where", "name", "status") } }.to_json }
    terminals.each do |terminal|
      address = terminal["address"]
      replies["get #{address} --json"] = { labels: terminal["labels"], title: terminal["title"], status_ms: terminal["status_ms"],
                                           status: { state: terminal["status"], msg: terminal["msg"] }.compact }.compact.to_json
    end
    replies
  end
end

RSpec.part do
  after { @world&.cleanup }

  def world(terminals, **options) = @world = PeekAgentWorld.new(terminals:, **options)

  def terminal(address, where:, name: nil, label: nil, status: "done", title: nil, status_ms: nil, msg: nil, agent: "claude-code", live: true)
    { "address" => address, "agent" => agent, "state" => live ? "live" : "exited", "where" => where, "name" => name, "status" => status,
      "labels" => label ? { "name" => label } : {}, "title" => title, "status_ms" => status_ms, "msg" => msg }.compact
  end

  requirement "名前なしで打つと、peek-agent は、一覧で選んだ端末へ、さかのぼれる行数を付けて attach する" do
    it "一覧で選んだ端末に --history 3000 を付けて attach する" do
      w = world([terminal("t1", where: "app / lead", label: "wren", title: "リード"),
                 terminal("t2", where: "app / workers app", label: "fizz", status: "working", title: "作業")], picked: "t2")
      result = w.peek_agent
      expect(result.exit_code).to eq(0), result.output
      expect(w.hc_calls("attach")).to eq [%w[attach --history 3000 t2]]
    end
  end

  requirement "一覧に、peek-agent は、動いている claude の端末だけを、いまのペインの端末を除いて出す" do
    it "シェル・裏の端末・終わった端末と自分の端末を除く" do
      w = world([terminal("t1", where: "app / lead", label: "wren", title: "リード"),
                 terminal("t2", where: "app / workers app", label: "fizz", status: "working", title: "作業"),
                 terminal("t3", where: "app / 1", agent: "zsh"),
                 terminal("t4", where: "app / lead", label: "moss", live: false),
                 terminal("t6", where: "", name: "feat-rails", agent: "env")], picked: "t1")
      result = w.peek_agent(env: { "HC_TERMINAL_ID" => "t2" })
      expect(result.exit_code).to eq(0), result.output
      expect(w.picker_rows.map { it.split("\t")[1] }).to eq ["t1"]
    end
  end

  requirement "名前か番号を渡すと、peek-agent は、一覧を出さずに、渡された claude の端末へ attach する" do
    it "札の名前・番号・hc の名前のどれでも見つける" do
      w = world([terminal("t1", where: "app / lead", label: "wren", title: "リード"),
                 terminal("t2", where: "app / workers app", label: "fizz", title: "作業"),
                 terminal("t5", where: "", name: "main-api"), terminal("t3", where: "app / 1", agent: "zsh")])
      %w[wren t2 main-api].each { expect(w.peek_agent(it).success?).to be true }
      expect(w.calls("fzf")).to be_empty
      expect(w.hc_calls("attach").map(&:last)).to eq %w[t1 t2 t5]
    end
  end

  requirement "ペインが閉じられて落ちるとき、peek-agent は、いまのペインの端末の札 peek.origin を消す" do
    it "attach の最中に SIGHUP を受けると、札を消してから signal で終わる" do
      w = world([terminal("t1", where: "app / lead", label: "wren")], hc_then: 'Process.kill("HUP", Process.ppid) if ARGV.first == "attach"; sleep 0.5')
      result = w.peek_agent("wren", env: { "HC_TERMINAL_ID" => "t9" })
      expect(result.exit_code).to be_nil
      expect(w.hc_calls("label").last).to eq %w[label t9 peek.origin=]
    end
  end

  requirement "見られる端末が無いとき、peek-agent は、理由を表示して失敗する" do
    it "シェルしか無ければ、見る端末が無いと標準エラーに出して終わる" do
      w = world([terminal("t3", where: "app / 1", agent: "zsh")])
      result = w.peek_agent
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("peek-agent: no live terminal to look at")
    end
  end
end
