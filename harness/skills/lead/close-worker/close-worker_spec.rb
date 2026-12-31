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
  if $world["broken"].include?("hc #{command}")
    warn "#{command} failed"
    exit 1
  end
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

RSpec.part do
  BIN = File.join(Sandbox::DOTFILES, "harness/skills/lead/close-worker/close-worker")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    sandbox.write("bin/hc", FAKE_HC, executable: true)
    File.symlink(BIN, sandbox.path("bin/close-worker"))
    @repo = sandbox.git_repository("repo")
    sandbox.git(@repo, "commit", "--allow-empty", "-m", "base")
    sandbox.git(@repo, "update-ref", "refs/remotes/origin/main", "HEAD")
    sandbox.folder("plans")
    set_world
  end

  def worker(address, name, lead: "t1", task: "5-3", folder: @repo, status: "idle", state: "live")
    labels = { "name" => name, "lead" => lead, "task" => task, "folder" => folder }.compact
    { "address" => address, "state" => state, "status" => { "state" => status }, "labels" => labels }
  end

  def set_world(terminals: [], broken: [])
    sandbox.write("bin/world.json", { "terminals" => terminals.to_h { |it| [it["address"], it] }, "broken" => broken }.to_json)
    File.delete(sandbox.path("bin/calls.log")) if File.exist?(sandbox.path("bin/calls.log"))
  end

  def close_worker(*args, env: {}, chdir: @repo)
    sandbox.run([sandbox.path("bin/close-worker"), *args], env: { "HC_TERMINAL_ID" => "t1" }.merge(env), chdir:)
  end

  def calls
    file = sandbox.path("bin/calls.log")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it) } : []
  end

  def actions = calls.select { %w[kill rm].include?(it[1]) }.map { it[1, 2] }

  def add_worktree(name)
    path = sandbox.path(name)
    sandbox.git(@repo, "worktree", "add", "-q", "-b", "branch-#{name}", path, "main")
    path
  end

  def write_gate(folder, plan_number, title:)
    text = "title: #{title}\npurpose: テスト。\nscope:\n  - '**'\nspec:\n  - 文\ndesign:\n  - 文\n"
    git_dir = sandbox.git(folder, "rev-parse", "--absolute-git-dir")
    File.write(File.join(git_dir, "gate.json"), JSON.generate("plan" => { "file" => sandbox.path("plans/#{plan_number}-close-worker.yml"), "text" => text }))
  end

  requirement "close-worker は、残っている物が無ければ、端末を終わらせ、記録を消し、閉じた作業者の名前を出す" do
    it "名前でも番号でも見つけ、kill の後に rm を打ち、閉じた名前を出す" do
      wt = add_worktree("repo-b")
      set_world(terminals: [worker("t2", "moss", folder: wt), worker("t3", "moss", lead: "t9", folder: wt), worker("t4", "ace", folder: wt)])
      by_name = close_worker("moss")
      expect(by_name.exit_code).to eq(0), by_name.output
      expect(by_name.stdout).to eq("closed: moss\n")
      expect(actions).to eq([["kill", "t2"], ["rm", "t2"]])
      by_number = close_worker("t4")
      expect(by_number.exit_code).to eq(0), by_number.output
      expect(by_number.stdout).to eq("closed: ace\n")
      expect(actions.last(2)).to eq([["kill", "t4"], ["rm", "t4"]])
    end
  end

  requirement "close-worker は、自分の lead のラベルでない端末を渡されると、自分の作業者でないと書いて閉じない" do
    it "lead のラベルが自分の番号でない端末は、kill も rm もせず 1 で終わる" do
      set_world(terminals: [worker("t2", "moss", lead: "t9")])
      result = close_worker("moss")
      expect(result.exit_code).to eq(1)
      expect(result.stderr).to include("not your worker")
      expect(actions).to eq([])
    end
  end

  requirement "close-worker は、作業者がまだ動いている場合、動いていると書いて閉じない" do
    it "status が working の端末は、kill も rm もせず 1 で終わる" do
      set_world(terminals: [worker("t2", "moss", status: "working")])
      result = close_worker("moss")
      expect(result.exit_code).to eq(1)
      expect(result.stderr).to include("still working")
      expect(actions).to eq([])
    end
  end

  requirement "close-worker は、作業者のフォルダで作業者に渡した計画の gate が開いている場合、開いている計画の名前を書いて閉じない" do
    it "task の番号と同じ番号の計画が開いていれば止まり、番号が違う計画なら閉じる" do
      wt = add_worktree("repo-b")
      write_gate(wt, "5-3", title: "閉じる前の確かめ")
      set_world(terminals: [worker("t2", "moss", task: "5-3", folder: wt)])
      result = close_worker("moss")
      expect(result.exit_code).to eq(1)
      expect(result.stderr).to include("gate is open")
      expect(result.stderr).to include("閉じる前の確かめ")
      expect(actions).to eq([])
      set_world(terminals: [worker("t3", "ace", task: "9-9", folder: wt)])
      other = close_worker("ace")
      expect(other.exit_code).to eq(0), other.output
      expect(actions).to eq([["kill", "t3"], ["rm", "t3"]])
    end
  end

  requirement "close-worker は、分けた場所に未コミットの変更か、main にも remote にも無いコミットがある場合、残っている物を並べて閉じない" do
    it "未コミットの変更と、main にも remote にも無いコミットを並べて止まり、remote にあるコミットは数えない" do
      wt = add_worktree("repo-b")
      set_world(terminals: [worker("t2", "moss", folder: wt)])
      sandbox.write("repo-b/note.txt", "x")
      uncommitted = close_worker("moss")
      expect(uncommitted.exit_code).to eq(1)
      expect(uncommitted.stderr).to include("note.txt")
      expect(actions).to eq([])
      sandbox.git(wt, "add", "note.txt")
      sandbox.git(wt, "commit", "-m", "work in the branch")
      committed = close_worker("moss")
      expect(committed.exit_code).to eq(1)
      expect(committed.stderr).to include("work in the branch")
      expect(actions).to eq([])
      sandbox.git(@repo, "update-ref", "refs/remotes/origin/work", sandbox.git(wt, "rev-parse", "HEAD"))
      remote = close_worker("moss")
      expect(remote.exit_code).to eq(0), remote.output
      expect(actions).to eq([["kill", "t2"], ["rm", "t2"]])
    end
  end

  requirement "close-worker は、main の作業場所で働いた作業者の場合、未コミットの変更を並べて出し、閉じる" do
    it "main の未コミットの変更を出した後、kill と rm を打って 0 で終わる" do
      set_world(terminals: [worker("t2", "moss", folder: @repo)])
      sandbox.write("repo/changed.txt", "x")
      result = close_worker("moss")
      expect(result.exit_code).to eq(0), result.output
      expect(result.stdout).to include("changed.txt")
      expect(result.stdout).to include("closed: moss")
      expect(actions).to eq([["kill", "t2"], ["rm", "t2"]])
    end
  end

  requirement "close-worker は、作業者のフォルダがもう無い場合、取り込みの後に片付いた物として閉じる" do
    it "folder のラベルのパスが無い作業者は、フォルダが無いと書いて閉じる" do
      set_world(terminals: [worker("t2", "moss", folder: sandbox.path("repo-b"))])
      result = close_worker("moss")
      expect(result.exit_code).to eq(0), result.output
      expect(result.stdout).to include("closed: moss")
      expect(result.stdout).to include("folder is gone")
      expect(actions).to eq([["kill", "t2"], ["rm", "t2"]])
    end
  end

  requirement "close-worker は、作業者か作業者のフォルダの状態を調べられない場合、調べられなかった理由を書いて閉じない" do
    it "居ない端末・失敗する hc get・folder のラベルが無いか相対パスの端末・git でないフォルダは、理由を書いて閉じない" do
      unknown = close_worker("nobody")
      expect(unknown.exit_code).to eq(1)
      expect(unknown.stderr).to include("no terminal named nobody")
      set_world(terminals: [worker("t2", "moss")], broken: ["hc get"])
      broken = close_worker("moss")
      expect(broken.exit_code).to eq(1)
      expect(broken.stderr).to include("hc get failed")
      set_world(terminals: [worker("t2", "moss", folder: nil)])
      unlabeled = close_worker("moss")
      expect(unlabeled.exit_code).to eq(1)
      expect(unlabeled.stderr).to include("no folder label")
      expect(unlabeled.stderr).to include("hc label t2 folder=<absolute path>")
      set_world(terminals: [worker("t2", "moss", folder: "repo-b")])
      relative = close_worker("moss")
      expect(relative.exit_code).to eq(1)
      expect(relative.stderr).to include("not an absolute path")
      expect(actions).to eq([])
      plain = sandbox.folder("plain")
      set_world(terminals: [worker("t2", "moss", folder: plain)])
      not_git = close_worker("moss")
      expect(not_git.exit_code).to eq(1)
      expect(not_git.stderr).to include("not a git repository")
      expect(actions).to eq([])
    end
  end
end
