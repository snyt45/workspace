require "json"
require_relative "../../../test/spec_helper"
require_relative "../../../test/sandbox"

require_relative "fakes"

FAKE_AGENT = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  File.open(File.join(__dir__, "launched.jsonl"), "a") do |file|
    file.puts({ "agent" => File.basename($0), "argv" => ARGV, "cwd" => Dir.pwd }.to_json)
  end
RUBY

FAKE_STATUSLINE = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  abort unless ARGV == ["pace"]
  file = File.join(__dir__, "pace.json")
  File.exist?(file) ? puts(File.read(file)) : abort
RUBY

FAKE_GATE = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  File.open(File.join(__dir__, "calls.log"), "a") { it.puts(["gate", *ARGV, Dir.pwd].to_json) }
  fail_file = File.join(__dir__, "gate_fail")
  if File.exist?(fail_file)
    $stdout.write(File.read(fail_file))
    exit 1
  end
RUBY

RSpec.part do
  BIN = File.join(Sandbox::DOTFILES, "harness/skills/lead/start-worker/start-worker")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    sandbox.write("bin/herdr-app", FAKE_HERDR_APP, executable: true)
    sandbox.write("bin/hc", FAKE_HC, executable: true)
    sandbox.write("bin/gate", FAKE_GATE, executable: true)
    sandbox.write("bin/claude", FAKE_AGENT, executable: true)
    sandbox.write("bin/cxgo", FAKE_AGENT, executable: true)
    sandbox.write(".sandbox-home/.claude/statusline.rb", FAKE_STATUSLINE, executable: true)
    File.symlink(BIN, sandbox.path("bin/start-worker"))
    sandbox.git_repository("repo")
    sandbox.folder("worktrees", "repo-b")
    set_world
  end

  def lead(name: "mina")
    { "address" => "t1", "pane" => "p1", "space" => "app", "tab" => "lead", "name" => name, "status" => "idle", "state" => "live", "created_ms" => 1, "screen" => "" }.compact
  end

  def set_world(launched: {})
    sandbox.write("bin/world.json", { "terminals" => [lead], "next" => 9,
                                      "launched" => { "status" => "working", "state" => "live", "screen" => "" }.merge(launched) }.to_json)
    sandbox.write(".sandbox-home/.config/herdr-app/mods/agent-cards/characters.json",
                  { "characters" => [{ "name" => "moss", "role" => "worker" }, { "name" => "ace", "role" => "lead" }] }.to_json)
    %w[bin/calls.log bin/launched.jsonl bin/gate_fail].each { File.delete(sandbox.path(it)) if File.exist?(sandbox.path(it)) }
  end

  def write_plan(relative, body: "title: テストの計画\n")
    sandbox.write(relative, body)
    sandbox.path(relative)
  end

  def start_worker(*args, input: "作業A")
    sandbox.run([sandbox.path("bin/start-worker"), *args], input:, env: { "HC_TERMINAL_ID" => "t1" })
  end

  def calls
    file = sandbox.path("bin/calls.log")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it) } : []
  end

  def do_calls = calls.select { |call| call[0] == "herdr-app" && call[1] == "do" }
  def do_call(name) = do_calls.find { |call| call[2] == name }
  def hc_calls = calls.select { |call| call[0] == "hc" }
  def options_of(call) = call.drop(3).each_slice(2).to_h { |key, value| [key.delete_prefix("--"), value] }

  def launch!
    call = do_calls.find { |it| %w[tab.new pane.split].include?(it[2]) } or raise "no launch call"
    sandbox.run(["sh", "-c", JSON.parse(options_of(call)["argv"])[2]])
    JSON.parse(sandbox.read("bin/launched.jsonl").lines.last)
  end

  requirement "start-worker は、workers タブが無いとき、タブを作って作業者を立て、名前を付ける" do
    it "タブを作り、名前と agent の札を付け、終わっても届いたとみなす" do
      set_world(launched: { "status" => "done" })
      result = start_worker("repo")
      expect(result.exit_code).to eq(0), result.output
      expect(result.stdout).to eq "name: moss\nterminal: t9\npane: p9\ntask: delivered\nagent cxgo (claude の使用量か戻る時刻が読めない: statusline.rb pace が失敗 (cxgo の枠も不明): exit 1)\n"
      expect(options_of(do_call("tab.new")).slice("space", "name", "focus")).to eq("space" => "sp-app", "name" => "workers app", "focus" => "false")
      expect(options_of(do_call("pane.rename"))).to eq("pane" => "p9", "name" => "moss")
      expect(hc_calls.map { |call| call.drop(1) }).to eq [["label", "t9", "name=moss"], ["label", "t9", "lead=t1"], ["label", "t9", "agent=cxgo"], ["label", "t9", "worktree=repo"], ["label", "t9", "folder=#{sandbox.path('repo')}"]]
      expect(launch!["cwd"]).to eq sandbox.path("repo")
    end
  end

  requirement "start-worker は、作業の文を、引用符・$・バッククォート・改行を変えずに決まりの後ろに付ける" do
    it "決まりの後ろに、渡した文を変えずに付ける" do
      task = "it's \"q\" $HOME `x`\n2行目"
      expect(start_worker("repo", input: task).exit_code).to eq 0
      prompt = launch!["argv"].last
      expect(prompt).to start_with("あなたは作業者です。")
      expect(prompt).to end_with("\n#{task}")
    end
  end

  requirement "start-worker は、--plan の yml を渡すと、作業するフォルダで gate plan と gate start を通してから作業者を立てる" do
    it "gate plan、gate start の順に打ってから、作業者を立てる" do
      plan = write_plan("repo/docs/plans/5-2-start-with-plan.yml", body: "title: テスト\n")
      result = start_worker("--plan", plan, "repo")
      expect(result.exit_code).to eq(0), result.output
      expect(gate_calls.map { |call| call[1, 3] }).to eq [["plan", plan, sandbox.path("repo")], ["start", plan, sandbox.path("repo")]]
      expect(calls.index { |call| call[0] == "gate" && call[1] == "start" }).to be < calls.index { |call| call[0] == "herdr-app" && call[2] == "tab.new" }
      expect(hc_calls.map { |call| call.drop(1) }).to include(["label", "t9", "task=5-2"])
      expect(launch!["argv"].last).to include("計画: #{plan}\n")
    end
  end

  requirement "start-worker は、計画のレビューが通らない時は、指摘を変えずに出し、作業者を立てずに 0 以外で終わる" do
    it "gate plan の出力をそのまま出し、gate start と作業者の起動をしない" do
      plan = write_plan("repo/docs/plans/5-2-start-with-plan.yml", body: "title: テスト\n")
      findings = "plan review found a required issue\nF1: 指摘の文\n"
      sandbox.write("bin/gate_fail", findings)
      result = start_worker("--plan", plan, "repo")
      expect(result.exit_code).to eq(1)
      expect(result.output).to eq(findings)
      expect(gate_calls.map { |call| call[1] }).to eq ["plan"]
      expect(do_calls).to be_empty
    end
  end

  def gate_calls = calls.select { |call| call[0] == "gate" }
end
