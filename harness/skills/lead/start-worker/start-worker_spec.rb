require "json"
require_relative "../../../test/spec_helper"
require_relative "../../../test/sandbox"

FAKE_HERDR_APP = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = __dir__
  WORLD = File.join(BIN, "world.json")
  $world = JSON.parse(File.read(WORLD))

  def save = File.write(WORLD, $world.to_json)
  def record(words) = File.open(File.join(BIN, "calls.log"), "a") { it.puts(words.to_json) }

  if ARGV.first == "ls"
    (puts "null"; exit) if $world["broken"].include?("herdr-app ls")
    spaces = $world["terminals"].group_by { it["space"] }.map do |space, in_space|
      tabs = in_space.group_by { it["tab"] }.map do |tab, in_tab|
        hidden = ->(terminal) { $world["broken"].include?("herdr-app ls pane") && terminal["created_ms"] >= 9 }
        terminals = in_tab.map { { "terminal" => it["address"], "pane" => (it["pane"] unless hidden.(it)) }.compact }
        { "id" => "tb-#{space}-#{tab}", "name" => tab, "terminals" => terminals }
      end
      { "id" => "sp-#{space}", "name" => space, "tabs" => tabs }
    end
    puts({ "spaces" => spaces }.to_json)
    exit
  end

  record(["herdr-app", *ARGV])
  name = ARGV[1]
  options = ARGV.drop(2).each_slice(2).to_h { |key, value| [key.delete_prefix("--"), value] }
  if $world["broken"].include?("herdr-app do #{name}")
    puts({ "error" => "#{name} failed" }.to_json)
    exit 1
  end

  start = lambda do |space, tab, with_pane|
    number = $world["next"]
    $world["next"] += 1
    launched = $world["launched"]
    $world["terminals"] << { "address" => "t#{number}", "pane" => "p#{number}", "space" => space, "tab" => tab, "status" => launched["status"],
                             "state" => launched["state"], "created_ms" => number, "screen" => launched["screen"], "cmd" => JSON.parse(options["argv"])[2] }
    save
    puts({ "space" => "sp-#{space}", "tab" => "tb-#{space}-#{tab}", "terminal" => "t#{number}", "pane" => ("p#{number}" if with_pane) }.compact.to_json)
  end

  case name
  when "tab.new" then start.(options["space"].delete_prefix("sp-"), options["name"], false)
  when "pane.split"
    beside = $world["terminals"].find { it["pane"] == options["pane"] }
    start.(beside["space"], beside["tab"], true)
  when "pane.rename" then puts "{}"
  end
RUBY

FAKE_HC = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = __dir__
  WORLD = File.join(BIN, "world.json")
  $world = JSON.parse(File.read(WORLD))
  $args = ARGV.dup
  $command = $args.shift

  def save = File.write(WORLD, $world.to_json)
  def record(words) = File.open(File.join(BIN, "calls.log"), "a") { it.puts(words.to_json) }
  def find(address) = $world["terminals"].find { it["address"] == address } or exit 1

  record(["hc", $command, *$args]) unless %w[get ls read].include?($command)
  case $command
  when "get"
    exit 1 if $world["broken"].include?("hc get")
    terminal = find($args.first)
    status = terminal["status"] && { "state" => terminal["status"] }
    puts({ "address" => terminal["address"], "created_ms" => terminal["created_ms"], "state" => terminal["state"], "status" => status,
           "labels" => terminal.slice("name", "agent", "lead") }.compact.to_json)
  when "ls"
    key, value = $args[$args.index("--label") + 1].split("=", 2)
    puts({ "terminals" => $world["terminals"].select { it[key] == value }.map { { "address" => it["address"] } } }.to_json)
  when "read"
    exit 1 if $world["broken"].include?("hc read")
    puts find($args.last)["screen"]
  when "send" then find($args.first)
  when "label"
    exit 1 if $world["broken"].include?("hc label") || ($args[1].start_with?("agent=") && $world["broken"].include?("hc label agent")) || ($args[1].start_with?("gate=") && $world["broken"].include?("hc label gate"))
    key, value = $args[1].split("=", 2)
    find($args.first)[key] = value
    save
  end
RUBY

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

RSpec.part do
  BIN = File.join(Sandbox::DOTFILES, "harness/skills/lead/start-worker/start-worker")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    sandbox.write("bin/herdr-app", FAKE_HERDR_APP, executable: true)
    sandbox.write("bin/hc", FAKE_HC, executable: true)
    sandbox.write("bin/claude", FAKE_AGENT, executable: true)
    sandbox.write("bin/cxgo", FAKE_AGENT, executable: true)
    sandbox.write(".sandbox-home/.claude/statusline.rb", FAKE_STATUSLINE, executable: true)
    File.symlink(BIN, sandbox.path("bin/start-worker"))
    sandbox.folder("repo")
    sandbox.folder("worktrees", "repo-b")
    set_world
  end

  def lead(name: "mina")
    { "address" => "t1", "pane" => "p1", "space" => "app", "tab" => "lead", "name" => name, "status" => "idle", "state" => "live", "created_ms" => 1, "screen" => "" }.compact
  end

  def terminal(address, pane, space: "app", tab: "workers app", name: nil, created: 2, status: "idle", state: "live", screen: "")
    { "address" => address, "pane" => pane, "space" => space, "tab" => tab, "name" => name, "status" => status,
      "state" => state, "created_ms" => created, "screen" => screen }.compact
  end

  def set_world(terminals: [lead], characters: { "worker" => ["moss"], "lead" => ["ace"] }, broken: [], launched: {})
    sandbox.write("bin/world.json", { "terminals" => terminals, "next" => 9, "broken" => broken,
                                      "launched" => { "status" => "working", "state" => "live", "screen" => "" }.merge(launched) }.to_json)
    sandbox.write(".sandbox-home/.config/herdr-app/mods/agent-cards/characters.json",
                  { "characters" => characters.flat_map { |role, names| names.map { |name| { "name" => name, "role" => role } } } }.to_json)
    %w[bin/calls.log bin/launched.jsonl].each { File.delete(sandbox.path(it)) if File.exist?(sandbox.path(it)) }
  end

  def start_worker(*args, input: "作業A", env: {})
    sandbox.run([sandbox.path("bin/start-worker"), *args], input:, env: { "HC_TERMINAL_ID" => "t1" }.merge(env))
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
      expect(hc_calls.map { |call| call.drop(1) }).to eq [["label", "t9", "name=moss"], ["label", "t9", "lead=t1"], ["label", "t9", "agent=cxgo"], ["label", "t9", "worktree=repo"]]
      expect(launch!["cwd"]).to eq sandbox.path("repo")
    end
  end

  requirement "start-worker は、herdr の外・知らない端末・無いフォルダ・空の文では、何も立てず理由を出して失敗する" do
    it "理由を1行に出し、herdr-app も hc も呼ばない" do
      no_herdr = start_worker("repo", env: { "HC_TERMINAL_ID" => nil })
      expect([no_herdr.exit_code, no_herdr.stderr]).to eq [1, "start-worker: not inside herdr (HC_TERMINAL_ID is not set)\n"]
      unknown = start_worker("repo", env: { "HC_TERMINAL_ID" => "t77" })
      expect([unknown.exit_code, unknown.stderr]).to eq [1, "start-worker: terminal t77 is not in any herdr space\n"]
      missing = start_worker("nowhere")
      expect([missing.exit_code, missing.stderr]).to eq [1, "start-worker: no such folder: #{sandbox.path('nowhere')}\n"]
      empty = start_worker("repo", input: "")
      expect([empty.exit_code, empty.stderr]).to eq [1, "start-worker: no task on stdin\n"]
      expect(calls).to eq []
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

  requirement "start-worker は、herdr-app の命令が失敗したとき、失敗した命令と理由を出して失敗する" do
    it "タブを作る命令が失敗したら、命令と理由を出し、ほかの札は付けない" do
      set_world(broken: ["herdr-app do tab.new"])
      result = start_worker("repo")
      expect([result.exit_code, result.stderr]).to eq [1, "start-worker: herdr-app do tab.new failed: tab.new failed\n"]
      expect(do_calls.map { |call| call[2] }).to eq ["tab.new"]
      expect(hc_calls).to be_empty
    end
  end
end
