require "json"
require_relative "../../../test/spec_helper"
require_relative "../../../test/sandbox"

FAKE_HC = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = __dir__
  WORLD = File.join(BIN, "world.json")
  $world = JSON.parse(File.read(WORLD))
  args = ARGV.dup
  command = args.shift
  File.open(File.join(BIN, "calls.log"), "a") { it.puts(["hc", command, *args].to_json) } unless %w[get ls read].include?(command)
  case command
  when "get"
    terminal = $world["terminals"].find { it["address"] == args.first } or exit 1
    puts terminal.to_json
  when "ls"
    list = $world["terminals"]
    while (index = args.index("--label"))
      key, value = args[index + 1].split("=", 2)
      list = list.select { it.dig("labels", key) == value }
      args.slice!(index, 2)
    end
    puts({ "terminals" => list.map { it.slice("address", "state") } }.to_json)
  when "read"
    puts $world["screen"]
  when "label"
    terminal = $world["terminals"].find { it["address"] == args.first } or exit 1
    key, value = args[1].split("=", 2)
    terminal["labels"][key] = value
    File.write(WORLD, $world.to_json)
  end
RUBY

FAKE_HERDR_APP = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = __dir__
  WORLD = File.join(BIN, "world.json")
  $world = JSON.parse(File.read(WORLD))

  def save = File.write(WORLD, $world.to_json)
  def record(words) = File.open(File.join(BIN, "calls.log"), "a") { it.puts(words.to_json) }

  if ARGV.first == "ls"
    spaces = $world["terminals"].group_by { it["space"] }.map do |space, in_space|
      tabs = in_space.group_by { it["tab"] }.map do |tab, in_tab|
        terminals = in_tab.map { |t| { "terminal" => t["address"], "pane" => t["pane"] } }
        { "id" => "tb-#{space}-#{tab}", "name" => in_tab.first["tab_name"], "terminals" => terminals }
      end
      { "id" => "sp-#{space}", "name" => space, "tabs" => tabs }
    end
    puts({ "spaces" => spaces }.to_json)
    exit
  end

  record(["herdr-app", *ARGV])
  command = ARGV[1]
  options = ARGV.drop(2).each_slice(2).to_h { |key, value| [key.delete_prefix("--"), value] }
  if command == "tab.new"
    space = options["space"].delete_prefix("sp-")
    number = $world["next"]
    $world["next"] += 1
    tab = "tab#{number}"
    $world["terminals"] << { "address" => "t#{number}", "pane" => "p#{number}", "space" => space, "tab" => tab,
                             "tab_name" => options["name"], "state" => "live", "status" => { "state" => "working" },
                             "pid" => 100 + number, "labels" => {} }
    save
    puts({ "space" => "sp-#{space}", "tab" => "tb-#{space}-#{tab}", "terminal" => "t#{number}" }.to_json)
  else
    puts "{}"
  end
RUBY

RSpec.part do
  BIN = File.join(Sandbox::DOTFILES, "harness/skills/lead/handoff/handoff-lead")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    sandbox.write("bin/hc", FAKE_HC, executable: true)
    sandbox.write("bin/herdr-app", FAKE_HERDR_APP, executable: true)
    sandbox.write(".sandbox-home/.config/herdr-app/mods/agent-cards/characters.json",
                  { "characters" => [{ "name" => "cyrus", "role" => "lead" }] }.to_json)
    File.symlink(BIN, sandbox.path("bin/handoff-lead"))
    @repo = sandbox.git_repository("repo")
    sandbox.git(@repo, "commit", "--allow-empty", "-m", "base")
    set_world
  end

  def set_world(screen: "Do you trust the files in this folder?\n> ")
    terminals = [{ "address" => "t1", "pane" => "p1", "space" => "app", "tab" => "tab1", "tab_name" => "lead",
                   "state" => "live", "status" => { "state" => "working" }, "pid" => 10,
                   "labels" => { "name" => "mina", "agent" => "claude" } }]
    sandbox.write("bin/world.json", { "terminals" => terminals, "next" => 9, "screen" => screen }.to_json)
    File.delete(sandbox.path("bin/calls.log")) if File.exist?(sandbox.path("bin/calls.log"))
  end

  def calls
    file = sandbox.path("bin/calls.log")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it) } : []
  end

  def do_calls = calls.select { |call| call[0] == "herdr-app" && call[1] == "do" }
  def hc_relabels = calls.select { |call| call[0] == "hc" && call[1] == "label" && call[3].to_s.start_with?("lead=") }
  def hc_sends = calls.select { |call| call[0] == "hc" && call[1] == "send" }
  def options_of(call) = call.drop(3).each_slice(2).to_h { |key, value| [key.delete_prefix("--"), value] }

  requirement "handoff-lead は、新しいリードから「引き継いだ」が届かない時は、ラベルを替えず、自分も閉じずに 0 でない終了コードで終わる" do
    it "返事が来ない時は、新しいリードの番号と画面の終わりを出し、作業者のラベルも替えず、自分のペインも閉じない" do
      result = sandbox.run([sandbox.path("bin/handoff-lead")], input: "受け継ぎの文",
                                                                 env: { "HC_TERMINAL_ID" => "t1", "HANDOFF_WAIT_SECONDS" => "0", "CLAUDE_GO" => nil }, chdir: @repo)
      expect(result.exit_code).to eq(1)
      expect(result.stderr).to include("t9")
      expect(result.stderr).to include("Do you trust the files in this folder?")
      expect(do_calls.map { |call| call[2] }).to include("tab.new")
      expect(options_of(do_calls.find { |call| call[2] == "tab.new" }).slice("space", "folder")).to eq("space" => "sp-app", "folder" => @repo)
      expect(hc_relabels).to eq([])
      expect(hc_sends).to eq([])
      expect(do_calls.select { |call| call[2] == "pane.close" }).to eq([])
    end
  end
end
