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
  File.open(File.join(BIN, "calls.log"), "a") { it.puts(["hc", command, *args].to_json) }
  case command
  when "ls"
    list = $world["terminals"].values
    while (index = args.index("--label"))
      key, value = args[index + 1].split("=", 2)
      list = list.select { it.dig("labels", key) == value }
      args.slice!(index, 2)
    end
    puts({ "terminals" => list.map { |it| it.slice("address", "state") } }.to_json)
  when "get"
    terminal = $world["terminals"][args.first] or exit 1
    puts terminal.to_json
  when "kill"
    terminal = $world["terminals"][args.first] or exit 1
    terminal["state"] = "finished"
  when "rm"
    $world["terminals"].delete(args.first) or exit 1
  end
  File.write(WORLD, $world.to_json)
RUBY

FAKE_GATE = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = __dir__
  File.open(File.join(BIN, "gate.calls"), "a") { it.puts([*ARGV, Dir.pwd].to_json) }
  replies = JSON.parse(File.read(File.join(BIN, "gate.json")))
  reply = replies[ARGV.first] || { "exit" => 0, "out" => "" }
  print reply["out"]
  exit reply["exit"]
RUBY

RSpec.part do
  BIN = File.join(Sandbox::DOTFILES, "harness/skills/lead/finish-worker/finish-worker")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    sandbox.write("bin/hc", FAKE_HC, executable: true)
    sandbox.write("bin/gate", FAKE_GATE, executable: true)
    File.symlink(BIN, sandbox.path("bin/finish-worker"))
    @repo = sandbox.git_repository("repo")
    sandbox.git(@repo, "commit", "--allow-empty", "-m", "base")
    sandbox.write("repo/.gate", "check:\n  - run: echo ok\n    when: '**'\npush:\n  before:\n    - echo push\n")
    sandbox.git(@repo, "add", ".gate")
    sandbox.git(@repo, "commit", "-q", "-m", "gate")
    sandbox.folder("plans")
    set_world(terminals: [worker("t2", "moss")])
    set_gate("ok" => { "exit" => 0, "out" => "committed: abc123 add thing\n" },
             "merge" => { "exit" => 0, "out" => "merged: abc123 add thing\n" })
  end

  def worker(address, name, lead: "t1", task: "5-3", folder: @repo, status: "idle", state: "live")
    labels = { "name" => name, "lead" => lead, "task" => task, "folder" => folder }.compact
    { "address" => address, "state" => state, "status" => { "state" => status }, "labels" => labels }
  end

  def set_world(terminals:)
    sandbox.write("bin/world.json", { "terminals" => terminals.to_h { |it| [it["address"], it] } }.to_json)
    %w[bin/calls.log bin/gate.calls].each { File.delete(sandbox.path(it)) if File.exist?(sandbox.path(it)) }
  end

  def set_gate(replies)
    sandbox.write("bin/gate.json", replies.to_json)
  end

  def add_worktree(name)
    path = sandbox.path(name)
    sandbox.git(@repo, "worktree", "add", "-q", "-b", "branch-#{name}", path, "main")
    path
  end

  def open_gate(folder)
    text = "title: テスト\npurpose: 目的。\nscope:\n  - '**'\nspec:\n  - 仕様\ndesign:\n  - 設計\n"
    plan_file = sandbox.path("plans/5-3-finish-worker.yml")
    File.write(File.join(sandbox.git(folder, "rev-parse", "--absolute-git-dir"), "gate.json"),
               JSON.generate("plan" => { "file" => plan_file, "text" => text }))
  end

  def finish(*args)
    sandbox.run([sandbox.path("bin/finish-worker"), *args], env: { "HC_TERMINAL_ID" => "t1" }, chdir: @repo)
  end

  def calls
    file = sandbox.path("bin/calls.log")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it) } : []
  end

  def actions = calls.select { %w[kill rm].include?(it[1]) }.map { it[1, 2] }

  def gate_commands
    file = sandbox.path("bin/gate.calls")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it).first } : []
  end

  requirement "finish-worker は、取り込みが失敗した時、理由とログの場所を出して、作業者を閉じずに 0 以外で終わる" do
    it "gate merge が失敗すれば kill も rm もせず、出力に理由とログの場所を出す" do
      wt = add_worktree("repo-b")
      open_gate(wt)
      set_world(terminals: [worker("t2", "moss", folder: wt)])
      set_gate("ok" => { "exit" => 0, "out" => "committed: abc123 add thing\n" },
               "merge" => { "exit" => 1, "out" => "gate: merge stopped at check, output: /tmp/merge.log\n" })
      result = finish("moss")
      expect(result.exit_code).not_to eq(0)
      expect(result.output).to include("merge stopped at check")
      expect(result.output).to include("/tmp/merge.log")
      expect(gate_commands).to eq %w[ok merge]
      expect(actions).to eq([])
    end
  end

  requirement "finish-worker は、main の作業場所の .gate に push の before が無いリポジトリでは、コミットの後で止まり、取り込まない" do
    it "gate ok だけを打ち、gate merge を打たず、作業者も閉じない" do
      sandbox.write("repo/.gate", "check:\n  - run: echo ok\n    when: '**'\n")
      sandbox.git(@repo, "add", ".gate")
      sandbox.git(@repo, "commit", "-q", "-m", "no push before")
      open_gate(@repo)
      result = finish("moss")
      expect(result.exit_code).to eq(0), result.output
      expect(gate_commands).to eq ["ok"]
      expect(actions).to eq([])
      expect(result.output).to include("push.before")
    end
  end
end
