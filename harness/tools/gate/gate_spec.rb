require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
class GateWorld < Sandbox
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  ROLE_MARKERS = %w[finder confirm plan].to_h { |role| [File.readlines(File.join(DOTFILES, "harness/tools/review/prompts/#{role}.md"), chomp: true).first, role] }
  FILES = %w[app/a.txt app/b.txt app/c.txt doc/readme.txt parts/clock/clock]
  SCOPES = { "app.yml" => %w[app/**], "parts.yml" => %w[parts/**], "shared.yml" => %w[doc doc/** shared/**], "doc.yml" => %w[doc/**] }
  TITLE = "fix: 入力を検証する"
  PURPOSE = "目的"
  def initialize
    super
    repo = git_repository("repo")
    FILES.each { write("repo/#{it}", content_of(it)) }
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    fake_claude("fake-claude", roles: ROLE_MARKERS)
    write("ai/finder.json", { findings: [] }.to_json)
    write("ai/confirm.json", { decisions: [] }.to_json)
    write("ai/plan.json", { findings: [] }.to_json)
    SCOPES.each_key { plan(it) }
  end
  def repo = path("repo")
  def plan(name = "app.yml", **changes)
    fields = { title: TITLE, purpose: PURPOSE, scope: SCOPES.fetch(name, %w[app/**]), spec: "仕様", design: "設計" }.merge(changes)
    fixes = fields.delete(:fixes)
    lines = ["title: \"#{fields[:title]}\"", "purpose: #{fields[:purpose]}", "scope:", *fields[:scope].map { "  - #{it}" },
             "spec:", "  - #{fields[:spec]}", "design:", "  - #{fields[:design]}"]
    lines << "fixes: #{fixes}" if fixes
    write(name, lines.join("\n") + "\n")
  end
  def review_fails!
    write("ai/finder.json", { findings: [{ file: "app/a.txt", line: 1, text: "読めない" }] }.to_json)
    write("ai/confirm.json", { decisions: [{ finding: "F1", scene: "読む", trace: [{ file: "app/a.txt", line: 1, quote: "changed again" }], reason: "目的に反する", required: true }] }.to_json)
  end
  def before_claude(code)
    script = File.read(path("bin/fake-claude"))
    write("bin/fake-claude", script.sub("\n", "\n#{code}\n"), executable: true)
  end
  def rewrite_during_claude(file, text) = before_claude("File.write(#{File.join(repo, file).inspect}, #{text.inspect})")
  def env
    { "PATH" => "#{path('bin')}:#{ENV['PATH']}", "REVIEW_AI" => path("bin/fake-claude"), "REVIEW_AI_TIMEOUT_SECONDS" => "60", "GATE_FILES" => nil, "HC_TERMINAL_ID" => nil }
  end
  def gate(*args, at: repo, env: {}) = run([GATE, *args], env: self.env.merge(env), chdir: at)
  def open_plan(file = "../app.yml", at: repo)
    planned = gate("plan", file, at:)
    planned.exit_code.zero? ? gate("start", file, at:) : planned
  end
  private
  def content_of(file)
    "#{File.basename(file)}\n"
  end
end
RSpec.part do
  let(:world) { GateWorld.new }
  after { world.cleanup }
  def repo = world.repo
  def merge_log = File.join(repo, ".git/gate/merge.log")
  def open_and_change(content = "changed\n", at: repo)
    world.open_plan(at:)
    world.write("#{File.basename(at)}/app/a.txt", content)
  end
  def add_side
    side = world.path("side")
    world.git(repo, "worktree", "add", "-q", side, "-b", "side")
    side
  end
  def commit_in(side)
    open_and_change(at: side)
    expect(world.gate("check", at: side).exit_code).to eq 0
    expect(world.gate("ok", at: side).exit_code).to eq 0
  end
  CHECK_ON_MERGE = "  - run: echo \"$GATE_FILES\" >> ../checks; test ! -e ../fail || { echo \"1 spec failed\"; exit 1; }\n    when: app/**\n"
  def prepare_merge(rules: CHECK_ON_MERGE)
    world.write("repo/harness/test/run", "#!/bin/sh\necho harness >> ../ran\ntest ! -e ../fail || { echo \"1 spec failed\"; echo \"failed parts: gate\"; exit 1; }\n", executable: true)
    world.write("repo/scripts/run_tests.rb", "#!/bin/sh\necho scripts >> ../ran\n", executable: true)
    world.write("bin/wt", "#!/bin/sh\necho \"$*\" >> ../wt.ran\ntest ! -e ../fail-wt || { echo \"wt: there are uncommitted changes\"; exit 1; }\n", executable: true)
    world.write("repo/.gate", "check:\n#{rules}push:\n  before:\n    - harness/test/run\n    - scripts/run_tests.rb\nmerge:\n  after: wt rm\n")
    world.git(repo, "add", "harness", "scripts", ".gate")
    world.git(repo, "commit", "-q", "-m", "tests")
  end
  def move_main
    world.write("repo/doc/readme.txt", "moved\n")
    world.git(repo, "commit", "-q", "-m", "moved", "doc/readme.txt")
  end
  def checked_files = File.exist?(world.path("checks")) ? world.read("checks") : ""
  def forget_checks = FileUtils.rm_f(world.path("checks"))
  def closed_record = JSON.parse(File.readlines(File.join(repo, ".git/gate/log.jsonl"), chomp: true).last)
  requirement "gate は、start で計画を開き、範囲の外の前からの変更は持ち込みとして残し、範囲の中の変更は対象にする" do
    it "開いて、範囲の中だけをコミットする" do
      world.write("repo/doc/readme.txt", "memo\n")
      world.write("repo/memo.txt", "memo\n")
      world.write("repo/app/b.txt", "early\n")
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      started = world.gate("start", "../app.yml")
      expect(started.exit_code).to eq 0
      expect(started.stdout).to include(GateWorld::TITLE, "app/**", "doc/readme.txt", "memo.txt")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "show", "--name-only", "--format=")).to eq "app/b.txt"
      expect(world.git(repo, "status", "--short")).to include("doc/readme.txt", "memo.txt")
    end
  end
  requirement "gate は、end-planning では、ラベルが計画中の時だけ外し、いつも成功で終わる" do
    it "git の外、端末の外、読めないラベルでも、何も書かずに成功で終わる" do
      world.fake_command("hc", exit_code: 1)
      outside = world.gate("end-planning", at: world.path("ai"))
      expect(world.calls("hc")).to eq []
      unreadable = world.gate("end-planning", env: { "HC_TERMINAL_ID" => "T1" })
      world.fake_command("hc", replies: { "get T1 --json" => "[" })
      broken = world.gate("end-planning", env: { "HC_TERMINAL_ID" => "T1" })
      expect([outside, unreadable, broken].map { [it.exit_code, it.output] }).to eq [[0, ""]] * 3
      expect(world.calls("hc").map(&:first)).to eq %w[get get]
    end
  end
  requirement "gate は、作業者の端末で start を断り、開かずにリードに頼むよう出す" do
    it "開かない" do
      world.fake_command("hc", replies: { "get T2 --json" => '{"labels":{"lead":"T1"}}' })
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      refused = world.gate("start", "../app.yml", env: { "HC_TERMINAL_ID" => "T2" })
      expect(refused.exit_code).to eq 1
      expect(refused.stderr).to include("ask the lead")
      expect(File.exist?(File.join(repo, ".git/gate.json"))).to be false
    end
  end
  requirement "gate は、作業者の端末で ok を断り、コミットせずにリードに報告するよう出す" do
    it "コミットしない" do
      open_and_change
      expect(world.gate("check").exit_code).to eq 0
      world.fake_command("hc", replies: { "get T2 --json" => '{"labels":{"lead":"T1"}}' })
      refused = world.gate("ok", env: { "HC_TERMINAL_ID" => "T2" })
      expect(refused.exit_code).to eq 1
      expect(refused.stderr).to include("report to the lead")
      expect(world.git(repo, "log", "--format=%s")).to eq "first"
    end
  end
  requirement "gate は、リードの端末と herdr の外では start と ok を今までどおり通す" do
    it "通す" do
      world.fake_command("hc", replies: { "get T1 --json" => '{"labels":{"name":"cyrus"}}' })
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      expect(world.gate("start", "../app.yml", env: { "HC_TERMINAL_ID" => "T1" }).exit_code).to eq 0
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok", env: { "HC_TERMINAL_ID" => "T1" }).exit_code).to eq 0
      expect(world.gate("start", "../app.yml").exit_code).to eq 0
      world.write("repo/app/a.txt", "changed again\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "log", "--format=%s")).to eq "#{GateWorld::TITLE}\n#{GateWorld::TITLE}\nfirst"
    end
  end
  requirement "gate は、端末を調べられない時も start と ok を今までどおり通す" do
    it "通す" do
      world.fake_command("hc", exit_code: 1)
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      expect(world.gate("start", "../app.yml", env: { "HC_TERMINAL_ID" => "T2" }).exit_code).to eq 0
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok", env: { "HC_TERMINAL_ID" => "T2" }).exit_code).to eq 0
      expect(world.git(repo, "log", "--format=%s")).to eq "#{GateWorld::TITLE}\nfirst"
    end
  end
  requirement "gate は、check を通っていないか、見せた差分が変わると、ok でコミットしない" do
    it "コミットしない" do
      File.symlink("../doc", File.join(repo, "app/link"))
      world.git(repo, "add", "app/link")
      world.git(repo, "commit", "-q", "-m", "link")
      open_and_change
      expect(world.gate("ok").exit_code).to eq 1
      expect(world.gate("check").exit_code).to eq 0
      world.write("repo/app/a.txt", "changed again\n")
      expect(world.gate("ok").exit_code).to eq 1
      expect(world.gate("check").exit_code).to eq 0
      File.unlink(File.join(repo, "app/link"))
      File.symlink("../parts", File.join(repo, "app/link"))
      expect(world.gate("ok").exit_code).to eq 1
      expect(world.git(repo, "log", "--format=%s")).to eq "link\nfirst"
    end
    it "check の途中でファイルが変わると、コミットしない" do
      open_and_change
      world.rewrite_during_claude("app/a.txt", "changed\nlate\n")
      changed = world.gate("check")
      expect(changed.exit_code).to eq 1
      expect(changed.stderr).to include("files changed during check (run gate check again)")
      stopped = world.gate("ok")
      expect(stopped.exit_code).to eq 1
      expect(world.git(repo, "log", "--format=%s")).to eq "first"
    end
  end
  requirement "gate は、検査かレビューに落ちた変更を ok でコミットしない" do
    it "コミットしない" do
      world.write("repo/.gate", "check:\n  - run: test ! -e app/fail\n    when: app/**\n")
      world.git(repo, "add", ".gate")
      world.git(repo, "commit", "-q", "-m", "gate rules")
      open_and_change
      world.write("repo/app/fail", "")
      failed_check = world.gate("check")
      expect(failed_check.exit_code).to eq 1
      expect(world.gate("ok").exit_code).to eq 1
      File.delete(world.path("repo/app/fail"))
      world.write("repo/app/a.txt", "changed again\n")
      world.review_fails!
      failed_review = world.gate("check")
      expect(failed_review.exit_code).to eq(1), failed_review.output
      expect(failed_review.output).to include("required finding")
      expect(world.gate("ok").exit_code).to eq 1
      expect(world.git(repo, "log", "--format=%s")).to eq "gate rules\nfirst"
    end
  end
  requirement "gate は、承認していないコメントを止め、承認した物と道具への指示と shebang は通す" do
    it "理由か例で始まるコメントを止め、承認すると通す" do
      open_and_change
      world.write("repo/app/b.rb", "# 理由: 回避策\n# 例: 出力\nx = 1\n")
      failed = world.gate("check")
      expect(failed.exit_code).to eq 1
      expect(failed.output).to include("app/b.rb:1（# 理由: 回避策）", "app/b.rb:2（# 例: 出力）")
      expect(world.gate("check", "--approve-comments").exit_code).to eq 0
      expect(world.gate("check").exit_code).to eq 0
    end
    it "道具への指示と shebang は通す" do
      open_and_change
      world.write("repo/app/b.rb", "# frozen_string_literal: true\nx = 1\n")
      world.write("repo/app/run", "#!/bin/sh\necho ok\n")
      expect(world.gate("check").exit_code).to eq 0
    end
  end
  requirement "gate は、check の後にコミットが増えると ok を、持ち込みのファイルに触れると check も ok も通さない" do
    it "通さない" do
      world.write("repo/doc/readme.txt", "memo\n")
      open_and_change
      expect(world.gate("check").exit_code).to eq 0
      world.write("repo/parts/clock/clock", "other\n")
      world.git(repo, "commit", "-q", "-m", "intrude", "parts/clock/clock")
      expect(world.gate("ok").exit_code).to eq 1
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq "intrude"
      expect(world.gate("check").exit_code).to eq 0
      world.write("repo/doc/readme.txt", "more\n")
      touched = world.gate("check")
      expect([world.gate("ok").exit_code, touched.exit_code]).to eq [1, 1]
      expect(touched.output).to include("✗ touched carried-in files: doc/readme.txt")
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq "intrude"
    end
  end
  requirement "gate は、start の後にコミットが増えても、check を打ち直せば、今のコミットとの差だけをコミットする" do
    it "開き直さずに通す" do
      open_and_change
      world.write("repo/parts/clock/clock", "other\n")
      world.git(repo, "commit", "-q", "-m", "main moved", "parts/clock/clock")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "show", "--name-only", "--format=", "HEAD")).to eq "app/a.txt"
      expect(world.git(repo, "log", "-1", "--skip=1", "--format=%s")).to eq "main moved"
    end
  end
  requirement "gate は、merge で、gate ok の済んだブランチを merge.after まで順に通し、main の作業場所の今のブランチに取り込む" do
    it "取り込む" do
      world.git(repo, "checkout", "-q", "-b", "trunk")
      prepare_merge
      side = add_side
      commit_in(side)
      result = world.gate("merge", "side")
      expect(result.exit_code).to eq 0
      hash = world.git(repo, "log", "-1", "--format=%h")
      expect(result.stdout).to include(hash, GateWorld::TITLE)
      expect(world.git(repo, "log", "--format=%s")).to eq "#{GateWorld::TITLE}\ntests\nfirst"
      expect(world.read("wt.ran")).to eq "rm side\n"
      expect(world.git(repo, "rev-parse", "--abbrev-ref", "HEAD")).to eq "trunk"
      expect(world.git(repo, "log", "-1", "--format=%s", "trunk")).to eq GateWorld::TITLE
    end
  end
  requirement "gate は、rebase 後の中身が check の時と違えば、merge で main との差分に当たる検査を流し、全部通った時だけ取り込む" do
    it "main が進んだ時は、main との差分のファイルだけを渡し、落ちたら取り込まない" do
      prepare_merge(rules: "#{CHECK_ON_MERGE}  - run: touch ../doc-checked\n    when: doc/**\n")
      side = add_side
      commit_in(side)
      move_main
      forget_checks
      world.write("fail", "")
      failed = world.gate("merge", "side")
      expect([failed.exit_code, world.git(repo, "log", "-1", "--format=%s")]).to eq [1, "moved"]
      expect(File.read(merge_log)).to include("1 spec failed")
      File.delete(world.path("fail"))
      forget_checks
      expect(world.gate("merge", "side").exit_code).to eq 0
      expect([checked_files, File.exist?(world.path("doc-checked"))]).to eq ["app/a.txt\n", false]
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
    end
    it "gate を通さないコミットがブランチにあれば流し、流した後のコミットは取り込まない" do
      prepare_merge(rules: "  - run: echo \"$GATE_FILES\" >> ../checks; test ! -e ../late || git commit -q --allow-empty -m untested\n    when: app/**\n")
      side = add_side
      commit_in(side)
      world.write("side/app/b.txt", "by hand\n")
      world.git(side, "commit", "-q", "-am", "by hand")
      forget_checks
      world.write("late", "")
      expect(world.gate("merge", "side").exit_code).to eq 0
      expect(checked_files).to eq "app/a.txt\napp/b.txt\n"
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq "by hand"
    end
  end
  requirement "gate は、merge で途中で失敗すると、理由と出力を残して止まり、取り込んだ後なら main も worktree も残す" do
    it "途中で止まる" do
      prepare_merge
      side = add_side
      open_and_change(at: side)
      expect(world.gate("check", at: side).exit_code).to eq 0
      still_open = world.gate("merge", "side")
      expect(still_open.exit_code).to eq 1
      expect(File.read(merge_log)).to include("gate ok")
      expect(world.git(side, "log", "--format=%s")).to eq "tests\nfirst"
      expect(world.git(repo, "log", "--format=%s")).to eq "tests\nfirst"
      expect(world.gate("ok", at: side).exit_code).to eq 0
      world.write("side/memo.txt", "memo\n")
      uncommitted = world.gate("merge", "side")
      expect(uncommitted.exit_code).to eq 1
      expect(File.read(merge_log)).to include("memo.txt")
      File.delete(world.path("side/memo.txt"))
      world.write("fail-wt", "")
      cleanup = world.gate("merge", "side")
      expect(cleanup.exit_code).to eq 1
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
      expect(Dir.exist?(side)).to be true
    end
  end
  def lines_with(changes = {}) = (1..10).map { "#{changes.fetch(it, it)}\n" }.join
  def merge_into_dirty_main
    world.write("repo/app/a.txt", lines_with)
    world.git(repo, "commit", "-q", "-am", "ten lines")
    prepare_merge
    side = add_side
    open_and_change(lines_with(1 => "side"), at: side)
    expect(world.gate("check", at: side).exit_code).to eq 0
    expect(world.gate("ok", at: side).exit_code).to eq 0
    yield
    world.gate("merge", "side")
  end
  def last_subject = world.git(repo, "log", "-1", "--format=%s")
  requirement "gate は、merge で、ステージが無く、未コミットの変更がぶつからなければ、変更を残して取り込む" do
    it "離れた行の変更を残して取り込む" do
      result = merge_into_dirty_main { world.write("repo/app/a.txt", lines_with(10 => "mine")) }
      expect([result.exit_code, last_subject]).to eq [0, GateWorld::TITLE]
      expect(world.read("repo/app/a.txt")).to eq lines_with(1 => "side", 10 => "mine")
      expect(world.git(repo, "diff", "--name-only")).to eq "app/a.txt"
      expect(world.git(repo, "stash", "list")).to eq ""
    end
  end
  requirement "gate は、merge で、ステージが無く、未コミットの変更がぶつかると、何も変えず、名前を出して止まる" do
    it "同じ行の変更では止まる" do
      result = merge_into_dirty_main { world.write("repo/app/a.txt", lines_with(1 => "mine")) }
      expect([result.exit_code, last_subject]).to eq [1, "tests"]
      expect(File.read(merge_log)).to include("conflict with uncommitted changes: app/a.txt")
      expect(world.read("repo/app/a.txt")).to eq lines_with(1 => "mine")
      expect(world.git(repo, "stash", "list")).to eq ""
    end
  end
  requirement "gate は、fixes に元のコミットを書いた計画を ok にすると、閉じた計画の記録に全桁のハッシュを fixes として残す" do
    it "引用符で囲んだ短いハッシュを全桁に直して残す" do
      original = world.git(repo, "rev-parse", "HEAD")
      world.plan("app.yml", fixes: %("#{original[0, 7]}"))
      open_and_change
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      expect(closed_record["fixes"]).to eq [original]
    end
  end
  requirement "gate は、fixes にリポジトリに無いコミットを書いた計画を plan で、AI のレビューの前に名前を出して断る" do
    it "レビューを呼ばずに、見つからないコミットの名前を出す" do
      world.plan("app.yml", fixes: %("0123456"))
      result = world.gate("plan", "../app.yml")
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("0123456")
      expect(File.exist?(world.path("ai/plan.prompt"))).to eq false
    end
  end
end
