require "json"
require_relative "../../../test/spec_helper"
require_relative "../../../test/sandbox"
require_relative "../start-worker/fakes"

FAKE_STATUSLINE_USAGE = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  abort "statusline: $HC_TERMINAL_ID is not set (run inside a hc terminal)" if ENV["HC_TERMINAL_ID"].to_s.empty?
  file = File.join(__dir__, "usage.txt")
  abort "statusline: no status line with a 5h or 7d field on the screen" unless File.exist?(file)
  puts File.read(file)
RUBY

RSpec.part do
  BIN = File.join(Sandbox::DOTFILES, "harness/skills/lead/lead-start/lead-start")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    sandbox.write("bin/herdr-app", FAKE_HERDR_APP, executable: true)
    sandbox.write("bin/hc", FAKE_HC, executable: true)
    sandbox.write(".sandbox-home/.claude/statusline.rb", FAKE_STATUSLINE_USAGE, executable: true)
    sandbox.write(".sandbox-home/.claude/usage.txt", "5h 47% 7d 56%\n")
    File.symlink(BIN, sandbox.path("bin/lead-start"))
    @repo = sandbox.git_repository("repo")
    sandbox.git(@repo, "commit", "--allow-empty", "-m", "base")
    sandbox.git(@repo, "update-ref", "refs/remotes/origin/main", "HEAD")
    set_world
  end

  def lead(name: "mina", tab: "lead")
    { "address" => "t1", "pane" => "p1", "space" => "app", "tab" => tab, "name" => name, "status" => "idle", "state" => "live", "created_ms" => 1, "screen" => "" }.compact
  end

  def worker(address, name, task:, worktree:, status: "working", created: 2)
    { "address" => address, "pane" => "p#{address.delete_prefix('t')}", "space" => "app", "tab" => "workers app", "name" => name,
      "task" => task, "worktree" => worktree, "status" => status, "state" => "live", "created_ms" => created, "screen" => "" }
  end

  def set_world(terminals: [lead], broken: [])
    sandbox.write("bin/world.json", { "terminals" => terminals, "next" => 9, "broken" => broken,
                                      "launched" => { "status" => "working", "state" => "live", "screen" => "" } }.to_json)
    File.delete(sandbox.path("bin/calls.log")) if File.exist?(sandbox.path("bin/calls.log"))
  end

  def lead_start(env: { "HC_TERMINAL_ID" => nil }, chdir: @repo)
    sandbox.run([sandbox.path("bin/lead-start")], env:, chdir:)
  end

  def calls
    file = sandbox.path("bin/calls.log")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it) } : []
  end

  def do_call(name) = calls.find { |call| call[0] == "herdr-app" && call[2] == name }
  def options_of(call) = call.drop(3).each_slice(2).to_h { |key, value| [key.delete_prefix("--"), value] }

  requirement "lead-start は、残っている作業・送っていないコミット・作業者・分けた場所・使用量を順に見出し付きで出す" do
    it "5つの見出しを順に付け、各中身を並べる" do
      sandbox.write("repo/docs/plans/work.md", "- [x] done\n- [ ] remaining one\n- [ ] remaining two\n")
      sandbox.git(@repo, "add", "docs")
      sandbox.git(@repo, "commit", "-m", "plan")
      sandbox.git(@repo, "commit", "--allow-empty", "-m", "unpushed")
      sha = sandbox.git(@repo, "rev-parse", "--short", "HEAD")
      sandbox.git(@repo, "worktree", "add", "-b", "other", sandbox.path("other"))
      set_world(terminals: [lead, worker("t2", "moss", task: "3-1", worktree: "repo-b")])
      sandbox.folder("repo/harness")
      result = lead_start(env: { "HC_TERMINAL_ID" => "t1" }, chdir: sandbox.path("repo/harness"))
      expect(result.exit_code).to eq(0), result.output
      headings = ["## 残っている作業", "## 送っていないコミット", "## 作業者", "## 分けた場所", "## 使用量"]
      positions = headings.map { result.stdout.index(it) }
      expect(positions).to all(be_a(Integer))
      expect(positions).to eq(positions.sort)
      expect(result.stdout).to include("docs/plans/work.md\n- [ ] remaining one\n- [ ] remaining two\n")
      expect(result.stdout).to include("#{sha} unpushed")
      expect(result.stdout).to include("name: moss  terminal: t2  status: working  task: 3-1  worktree: repo-b")
      expect(result.stdout).to include(sandbox.path("other"))
      expect(result.stdout.lines.grep(/\A#{Regexp.escape(sandbox.path('repo'))} /)).to be_empty
      expect(result.stdout).to include("5h 47% 7d 56%")
    end
  end

  requirement "lead-start は、残っている作業の行が200字を超える時は200字で切って出す" do
    it "200字より長い行を200字にする" do
      long = "- [ ] #{'あ' * 250}"
      sandbox.write("repo/docs/plans/work.md", "#{long}\n")
      result = lead_start(env: { "HC_TERMINAL_ID" => "t1" })
      expect(result.exit_code).to eq(0), result.output
      expect(result.stdout).to include("#{long[0, 200]}\n")
      expect(result.stdout).not_to include(long)
      expect(result.stdout.lines.grep(/\A- \[ \]/).map { it.chomp.size }).to eq([200])
    end
  end

  requirement "lead-start は、作業者ごとに名前・番号・状態・計画の番号・作業する場所を1行で出す" do
    it "作業者ごとに5つを1行に並べる" do
      set_world(terminals: [lead, worker("t2", "moss", task: "3-1", worktree: "repo-b", status: "working"),
                            worker("t3", "ace", task: "4-2", worktree: "repo-c", status: "idle", created: 3)])
      result = lead_start(env: { "HC_TERMINAL_ID" => "t1" })
      expect(result.exit_code).to eq(0), result.output
      expect(result.stdout).to include("name: moss  terminal: t2  status: working  task: 3-1  worktree: repo-b\n")
      expect(result.stdout).to include("name: ace  terminal: t3  status: idle  task: 4-2  worktree: repo-c\n")
    end
  end

  requirement "lead-start は、調べられない物がある時は見出しの下に理由を書き、残りを出して 0 以外で終わる" do
    it "使用量が読めない時は理由を書き、ほかの4つを出して 1 で終わる" do
      File.delete(sandbox.path(".sandbox-home/.claude/usage.txt"))
      result = lead_start(env: { "HC_TERMINAL_ID" => "t1" })
      expect(result.exit_code).to eq(1)
      expect(result.stdout).to include("## 使用量\nstatusline: no status line with a 5h or 7d field on the screen\n")
      ["## 残っている作業", "## 送っていないコミット", "## 作業者", "## 分けた場所"].each do |heading|
        expect(result.stdout).to include(heading)
      end
    end
  end

  requirement "lead-start は、herdr の中で打つと、自分のタブの名前を lead にして space の一番左に置く" do
    it "自分のタブを lead に改名し、index 1 へ移す" do
      set_world(terminals: [lead(tab: "mine")])
      result = lead_start(env: { "HC_TERMINAL_ID" => "t1" })
      expect(result.exit_code).to eq(0), result.output
      expect(options_of(do_call("tab.rename"))).to eq("id" => "tb-app-mine", "name" => "lead")
      expect(options_of(do_call("tab.move"))).to eq("id" => "tb-app-mine", "index" => "1")
    end
  end

  requirement "lead-start は、herdr の外で打つと、作業者の見出しの下に herdr の外と書き、タブを動かさない" do
    it "作業者を herdr の外と書き、herdr-app を呼ばない" do
      set_world
      result = lead_start
      expect(result.stdout).to include("## 作業者\nherdr の外\n")
      expect(calls.select { |call| call[0] == "herdr-app" }).to be_empty
    end
  end
end
