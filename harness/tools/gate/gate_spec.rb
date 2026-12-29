require "json"
require "shellwords"
require "yaml"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "records"
class GateWorld < Sandbox
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  ROLE_MARKERS = %w[first adversarial confirm plan].to_h { |role| [File.readlines(File.join(DOTFILES, "harness/tools/review/prompts/#{role}.md"), chomp: true).first, role] }
  FILES = %w[app/a.txt app/b.txt app/c.txt doc/readme.txt parts/clock/clock]
  SCOPES = { "app.yml" => %w[app/**], "parts.yml" => %w[parts/**], "shared.yml" => %w[doc doc/** shared/**], "doc.yml" => %w[doc/**] }
  TITLE = "fix: 入力を検証する"
  PURPOSE = "目的"
  FAKE_HC_WITH_LABELS = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    require "json"
    BIN = __dir__
    WORLD = File.join(BIN, "hc-world.json")
    File.open(File.join(BIN, "hc.calls"), "a") { it.puts({ "argv" => ARGV, "cwd" => Dir.pwd }.to_json) }
    $world = JSON.parse(File.read(WORLD))
    command, *args = ARGV
    exit 1 if $world["broken"].include?(command) || $world["broken"].include?([command, args[1]].compact.join(" "))
    case command
    when "get"
      terminal = $world["terminals"].find { it["address"] == args.first } or exit 1
      puts({ "address" => terminal["address"], "labels" => terminal["labels"] }.to_json)
    when "ls"
      wanted = ARGV.each_cons(2).select { |flag, _| flag == "--label" }.to_h { |_, pair| pair.split("=", 2) }
      terminals = $world["terminals"].select { |terminal| wanted.all? { |key, value| terminal["labels"][key] == value } }
      puts({ "terminals" => terminals.map { |terminal| { "address" => terminal["address"] } } }.to_json)
    when "label"
      terminal = $world["terminals"].find { it["address"] == args.first } or exit 1
      key, value = args[1].split("=", 2)
      terminal["labels"][key] = value
      File.write(WORLD, $world.to_json)
    end
  RUBY
  def initialize
    super
    repo = git_repository("repo")
    FILES.each { write("repo/#{it}", content_of(it)) }
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    fake_claude("fake-claude", roles: ROLE_MARKERS)
    write("ai/first.json", { findings: [] }.to_json)
    write("ai/adversarial.json", { findings: [] }.to_json)
    write("ai/confirm.json", { decisions: [] }.to_json)
    write("ai/plan.json", { findings: [] }.to_json)
    SCOPES.each_key { plan(it) }
  end
  def repo = path("repo")
  def plan(name = "app.yml", **changes)
    fields = { title: TITLE, purpose: PURPOSE, scope: SCOPES.fetch(name, %w[app/**]), spec: "仕様", design: "設計" }.merge(changes)
    write(name, "title: \"#{fields[:title]}\"\npurpose: #{fields[:purpose]}\nscope:\n#{fields[:scope].map { "  - #{it}" }.join("\n")}\nspec:\n  - #{fields[:spec]}\ndesign:\n  - #{fields[:design]}\n")
  end
  def review_fails!
    write("ai/first.json", { findings: [{ file: "app/a.txt", line: 1, text: "読めない" }] }.to_json)
    write("ai/confirm.json", { decisions: [{ finding: "F1", scene: "読む", trace: [{ file: "app/a.txt", line: 1, quote: "changed" }], reason: "目的に反する", required: true }] }.to_json)
  end
  def plan_answers(answer) = write("ai/plan.json", answer.to_json)
  def before_claude(code)
    script = File.read(path("bin/fake-claude"))
    write("bin/fake-claude", script.sub("\n", "\n#{code}\n"), executable: true)
  end
  def rewrite_during_claude(file, text) = before_claude("File.write(#{File.join(repo, file).inspect}, #{text.inspect})")
  def awaited(name) = "200.times { break if File.exist?(#{path(name).inspect}); sleep 0.05 }"
  def mark_first_confirmation(after:)
    real = ENV["PATH"].split(":").map { File.join(it, "git") }.find { File.executable?(it) }
    write("bin/git", <<~SH, executable: true)
      #!/bin/sh
      '#{real}' "$@"
      status=$?
      case "$*" in *"rev-parse HEAD") test -e '#{path(after)}' && touch '#{path('confirmed')}' ;; esac
      exit $status
    SH
  end
  def env
    { "PATH" => "#{path('bin')}:#{ENV['PATH']}", "REVIEW_AI" => path("bin/fake-claude"), "REVIEW_AI_TIMEOUT_SECONDS" => "60", "GATE_FILES" => nil, "HC_TERMINAL_ID" => nil }
  end
  def gate(*args, at: repo, env: {}) = run([GATE, *args], env: self.env.merge(env), chdir: at)
  def open_plan(file = "../app.yml", at: repo)
    planned = gate("plan", file, at:)
    planned.exit_code.zero? ? gate("start", file, at:) : planned
  end
  def fake_hc(terminals: {}, broken: [])
    write("bin/hc-world.json", { "terminals" => terminals.map { |address, labels| { "address" => address, "labels" => labels } }, "broken" => broken }.to_json)
    write("bin/hc", FAKE_HC_WITH_LABELS, executable: true)
    FileUtils.rm_f(path("bin/hc.calls"))
  end
  def hc_labels(address) = JSON.parse(read("bin/hc-world.json"))["terminals"].find { it["address"] == address }&.fetch("labels")
  def set_hc_label(address, key, value)
    data = JSON.parse(read("bin/hc-world.json"))
    data["terminals"].find { it["address"] == address }["labels"][key] = value
    write("bin/hc-world.json", data.to_json)
  end
  private
  def content_of(file)
    "#{File.basename(file)}\n"
  end
end
RSpec.part do
  TERMINAL = { "HC_TERMINAL_ID" => "T1" }
  let(:world) { GateWorld.new }
  after { world.cleanup }
  def repo = world.repo
  def state_path = File.join(repo, ".git/gate.json")
  def attempts = JSON.parse(File.read(state_path))["attempts"]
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
  requirement "gate は、plan に無いファイルの場所を渡されると、5つの欄が空のひな形を書く" do
    it "無いフォルダも作って書き、埋めずに打つと全部の欄を足りないと断る" do
      written = world.gate("plan", "../new/a plan.yml")
      file = world.path("new/a plan.yml")
      again = world.gate("plan", "../new/a plan.yml")
      expect([written.exit_code, again.exit_code]).to eq [0, 1]
      expect(written.stdout).to include(file, "fill in the keys", "gate plan #{Shellwords.escape(file)}")
      expect(YAML.safe_load(File.read(file))).to eq %w[title purpose scope spec design].to_h { [it, nil] }
      expect(again.stderr).to include("keys: title, purpose, scope, spec, design")
      expect(File.exist?(world.path("ai/plan.prompt"))).to be false
    end
  end
  requirement "gate は、欄が足りないか使い方が違うと、AI に聞かず、plan も start も断る" do
    it "足りない所を全部出して断る" do
      world.write("app.yml", "title: 題\npurpose: \"\"\nscope: app/**\n")
      bad = world.gate("plan", "../app.yml")
      missing = world.gate("start", "../none.yml")
      usage = world.gate("plan")
      world.plan("app.yml", title: "あ" * 31, spec: "検証の結果を返し、それを保存する")
      wording = world.gate("plan", "../app.yml")
      expect([bad.exit_code, missing.exit_code, usage.exit_code, wording.exit_code]).to eq [1, 1, 1, 1]
      expect(wording.stderr).to include("title (over 30 chars)", "spec 1 (has a pointing word: それ)")
      expect(bad.stderr).to include("purpose", "scope", "spec", "design")
      expect(missing.stderr).to include("no plan file", "none.yml")
      expect(usage.stderr).to include("usage: gate plan <plan.yml>")
      expect(File.exist?(world.path("ai/plan.prompt"))).to be false
      expect(File.exist?(state_path)).to be false
    end
  end
  requirement "gate は、plan がひな形を書くと、計画中を画面に出してラベルに残す" do
    it "1行で出し、ラベルを外さない" do
      world.fake_command("hc")
      written = world.gate("plan", "../new.yml", env: TERMINAL)
      expect(written.stderr).to eq "progress 計画中\n"
      expect(world.calls("hc")).to eq [%w[label T1 gate=計画中]]
    end
  end
  requirement "gate は、end-planning では、ラベルが計画中の時だけ外し、いつも成功で終わる" do
    it "計画中なら外し、ほかの文は残す" do
      labels = ["計画中", "テスト中"].map do |label|
        world.fake_command("hc", replies: { "get T1 --json" => { labels: { gate: label } }.to_json })
        world.gate("end-planning", env: TERMINAL).exit_code
      end
      expect(labels).to eq [0, 0]
      expect(world.calls("hc")).to eq [%w[get T1 --json], %w[label T1 gate=], %w[get T1 --json]]
    end

    it "git の外、端末の外、読めないラベルでも、何も書かずに成功で終わる" do
      world.fake_command("hc", exit_code: 1)
      outside = world.gate("end-planning", at: world.path("ai"))
      expect(world.calls("hc")).to eq []
      unreadable = world.gate("end-planning", env: TERMINAL)
      world.fake_command("hc", replies: { "get T1 --json" => "[" })
      broken = world.gate("end-planning", env: TERMINAL)
      expect([outside, unreadable, broken].map { [it.exit_code, it.output] }).to eq [[0, ""]] * 3
      expect(world.calls("hc").map(&:first)).to eq %w[get get]
    end
  end
  requirement "gate は、plan のレビューの間、計画のレビュー中を画面とラベルに出して外す" do
    it "通る時も落ちる時も外し、レビューを始めない時は出さない" do
      world.fake_command("hc")
      passed = world.gate("plan", "../app.yml", env: TERMINAL)
      world.write("ai/plan.fail", "broken")
      broken = world.gate("plan", "../doc.yml", env: TERMINAL)
      world.write("app.yml", "title: 題\n")
      short = world.gate("plan", "../app.yml", env: TERMINAL)
      expect([passed, broken, short].map(&:exit_code)).to eq [0, 1, 1]
      expect(passed.stderr).to eq "progress 計画のレビュー中\n"
      expect(world.calls("hc")).to eq [%w[label T1 gate=計画のレビュー中], %w[label T1 gate=]] * 2
    end
  end
  requirement "gate は、merge の間の段を画面とラベルに出して外す" do
    def merge_after_main_moved(check)
      world.fake_command("hc")
      prepare_merge(rules: "  - run: #{check}\n    when: app/**\n")
      commit_in(side = add_side)
      move_main
      world.gate("merge", "side", env: TERMINAL)
    end

    it "検査の間だけ、取り込み前のテスト中に替える" do
      result = merge_after_main_moved("\"true\"")
      texts = ["main へ取り込み中", "取り込み前のテスト中", "main へ取り込み中"]
      expect(result.exit_code).to eq(0), result.output
      expect(result.stderr.lines(chomp: true).grep(/\Aprogress /)).to eq texts.map { "progress #{it}" }
      expect(world.calls("hc").map(&:last)).to eq [*texts, ""].map { "gate=#{it}" }
    end

    it "検査が落ちても、途中で止められても、ラベルを外す" do
      merged = merge_after_main_moved("test ! -e ../stop || kill -INT $PPID; test ! -e ../fail")
      expect(merged.exit_code).to eq 0
      %w[fail stop].each do |switch|
        FileUtils.rm_f(world.path("fail"))
        world.write(switch, "")
        world.write("side/app/a.txt", "#{switch}\n")
        world.git(world.path("side"), "commit", "-q", "-m", switch, "app/a.txt")
        expect(world.gate("merge", "side", env: TERMINAL).exit_code).not_to eq 0
        expect(world.calls("hc").last).to eq %w[label T1 gate=]
      end
    end
  end
  requirement "gate は、before-push の間、push 前のテスト中を画面とラベルに出して外す" do
    it "通る時も、落ちる時も、途中で止められた時も外す" do
      world.fake_command("hc")
      codes = ["\"true\"", "\"false\"", "kill -INT $PPID"].map do |step|
        world.write("repo/.gate", "push:\n  before:\n    - #{step}\n")
        result = world.gate("before-push", env: TERMINAL)
        expect(result.stderr).to include("progress push 前のテスト中")
        result.exit_code == 0
      end
      expect(codes).to eq [true, false, false]
      expect(world.calls("hc")).to eq [["label", "T1", "gate=push 前のテスト中"], %w[label T1 gate=]] * 3
    end
  end
  requirement "gate は、plan と before-push では、端末の外とラベルを書けない時も合否を変えない" do
    it "端末の外では hc を呼ばず、書けなくても成功で終わる" do
      world.write("repo/.gate", "push:\n  before:\n    - \"true\"\n")
      world.fake_command("hc", exit_code: 1)
      outside = [world.gate("plan", "../app.yml"), world.gate("before-push")]
      expect(world.calls("hc")).to eq []
      inside = [world.gate("plan", "../app.yml", env: TERMINAL), world.gate("before-push", env: TERMINAL)]
      expect([*outside, *inside].map(&:exit_code)).to eq [0] * 4
    end
  end
  requirement "gate は、log と tests では、ラベルを読まず、書かない" do
    it "hc を呼ばない" do
      world.fake_command("hc")
      open_and_change
      expect(world.gate("check").exit_code).to eq 0
      %w[log tests].each { expect(world.gate(it, env: TERMINAL).exit_code).to eq 0 }
      expect(world.calls("hc")).to eq []
    end
  end
  requirement "gate は、開いている間は2つ目の start を断り、開いていない間は check と ok を断る" do
    it "断る" do
      expect(world.open_plan.exit_code).to eq 0
      again = world.gate("start", "../doc.yml")
      expect(again.exit_code).to eq 1
      expect(again.stderr).to include(GateWorld::TITLE)
      expect(world.gate("abort").exit_code).to eq 0
      expect([world.gate("check").exit_code, world.gate("ok").exit_code]).to eq [1, 1]
      expect(File.exist?(state_path)).to be false
    end
  end
  requirement "gate は、開いている間の plan では、開いている計画を変えずに、渡された計画を見る" do
    it "渡された計画だけをレビューする" do
      expect(world.open_plan.exit_code).to eq 0
      opened = File.read(state_path)
      world.plan("doc.yml", title: "別の題")
      planned = world.gate("plan", "../doc.yml")
      expect(planned.exit_code).to eq 0
      expect(planned.stdout).to include("passed: 別の題", world.path("doc.yml"))
      expect(File.read(state_path)).to eq opened
    end
  end
  requirement "gate は、plan のレビューで必須の指摘か実行の失敗を見つけると、通さない" do
    it "指摘を全部出して断る" do
      world.plan_answers(findings: [{ place: "仕様 1", text: "何を見れば満たしたか分からない", required: true, reason: "できたかを決められない", evidence: "計画 仕様 1" }])
      required = world.gate("plan", "../app.yml")
      expect(required.exit_code).to eq 1
      expect(required.stderr).to include("仕様 1", "何を見れば満たしたか分からない", "できたかを決められない")
      world.write("ai/plan.fail", "broken")
      broken = world.gate("plan", "../app.yml")
      expect(broken.exit_code).to eq 1
      expect(broken.stderr).to include("broken")
    end
  end
  requirement "gate は、plan で通った事と任意の指摘を1件1行で出し、gate は開かない" do
    it "出して終わる" do
      world.plan_answers(findings: [
        { place: "仕様 2", text: "境界の値が決まっていない", required: false, reason: "細部", evidence: "計画 仕様 2" },
        { place: "仕様 3", text: "無い時の扱いが決まっていない", required: false, reason: "細部", evidence: "計画 仕様 3" },
      ])
      result = world.gate("plan", "../app.yml")
      expect(result.exit_code).to eq 0
      lines = result.stdout.lines
      expect(lines.first).to include("passed", GateWorld::TITLE)
      expect(lines.find { it.include?("境界の値が決まっていない") }).to include("仕様 2", "細部")
      expect(lines.find { it.include?("無い時の扱いが決まっていない") }).to include("仕様 3", "細部")
      expect(File.exist?(state_path)).to be false
    end
  end
  requirement "gate は、plan の打ち直しで前の指摘の直り具合を出し、直っていなければ通さない" do
    it "直り具合を出して通す" do
      world.plan("app.yml", spec: "前")
      world.plan_answers(findings: [{ place: "仕様 1", text: "甲", required: true, reason: "r", evidence: "e" }])
      expect(world.gate("plan", "../app.yml").exit_code).to eq 1
      world.plan("app.yml", spec: "後")
      world.plan_answers(findings: [], previous: [{ finding: "F1", fixed: false, reason: "残る" }])
      not_fixed = world.gate("plan", "../app.yml")
      expect(not_fixed.exit_code).to eq 1
      expect(not_fixed.stderr).to include("仕様 1", "甲", "残る")
      world.plan("app.yml", spec: "後2")
      world.plan_answers(findings: [], previous: [{ finding: "F1", fixed: true, reason: "直した" }])
      fixed = world.gate("plan", "../app.yml")
      expect(fixed.exit_code).to eq 0
      expect(fixed.stdout).to include("仕様 1", "甲")
    end
  end
  requirement "gate は、今の文のまま plan に通っていない計画を start で開かず、打つコマンドを出す" do
    it "レビュー前、必須の指摘の後、直した後、前の形の記録を断り、AI に聞かない" do
      command = "gate plan #{Shellwords.escape(world.path("app.yml"))}"
      never = world.gate("start", "../app.yml")
      world.plan_answers(findings: [{ place: "仕様 1", text: "甲", required: true, reason: "r", evidence: "e" }])
      world.gate("plan", "../app.yml")
      failed = world.gate("start", "../app.yml")
      world.plan("app.yml", spec: "後")
      world.plan_answers(findings: [], previous: [{ finding: "F1", fixed: true, reason: "直した" }])
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      world.plan("app.yml", spec: "後。")
      edited = world.gate("start", "../app.yml")
      world.plan("app.yml", spec: "後")
      record = Dir[File.join(repo, ".git/gate/plan-reviews/*.json")].first
      File.write(record, JSON.generate(JSON.parse(File.read(record)).except("passed")))
      old = world.gate("start", "../app.yml")
      results = [never, failed, edited, old]
      expect(results.map(&:exit_code)).to eq [1] * 4
      expect(results.map(&:stderr)).to all(include(command))
      expect(File.exist?(state_path)).to be false
    end
  end
  requirement "gate は、plan に通った時のままの計画を、AI に聞かずに、閉じた後も開く" do
    it "開き直しでもレビューしない" do
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      File.delete(world.path("ai/plan.prompt"))
      expect(world.gate("start", "../app.yml").exit_code).to eq 0
      expect(world.gate("abort").exit_code).to eq 0
      expect(world.gate("start", "../app.yml").exit_code).to eq 0
      expect(File.exist?(world.path("ai/plan.prompt"))).to be false
    end
  end
  requirement "gate は、不合格が3回になると check を断り、開き直すと数え直す" do
    it "数え直す" do
      world.review_fails!
      open_and_change
      3.times { expect(world.gate("check").exit_code).to eq 1 }
      fourth = world.gate("check")
      expect([fourth.exit_code, attempts.size]).to eq [1, 3]
      expect(fourth.stderr).to include("look at the plan again", "gate abort, gate plan and gate start")
      world.gate("abort")
      world.open_plan
      expect([world.gate("check").exit_code, attempts.size]).to eq [1, 1]
    end
  end
  requirement "gate は、.gate の glob に当たる変更だけの検査を、対象を GATE_FILES に渡して走らせる" do
    it "走らせる" do
      world.plan("app.yml", scope: %w[app/** doc/**])
      world.write("repo/.gate", <<~'YAML')
        check:
          - run: test "$GATE_FILES" = app/a.txt
            when: app/**
          - run: test ! -f app/broke || { echo 検査失敗; exit 1; }
            when: app/**
          - run: "false"
            when: doc/**
      YAML
      open_and_change
      expect(world.gate("check").exit_code).to eq 0
      world.write("repo/app/broke", "")
      broken = world.gate("check")
      expect(broken.exit_code).to eq 1
      expect(broken.output).to include("検査失敗")
    end
  end
  requirement "gate は、ok でコミットすると記録を残し、gate log で新しい順とコミットごとの画面を出し、worktree を消しても読める" do
    it "記録を出し直す" do
      world.write("repo/.gate", "check:\n  - run: test -f app/fixed || { echo 失敗の中身; exit 1; }\n    when: app/**\n")
      open_and_change
      expect(world.gate("check").output).to include("失敗の中身")
      world.write("repo/app/fixed", "")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      first_hash = world.git(repo, "rev-parse", "--short", "HEAD")
      open_and_change("changed again\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      second_hash = world.git(repo, "rev-parse", "--short", "HEAD")
      log = world.gate("log")
      expect(log.exit_code).to eq 0
      rows = log.stdout.lines
      expect(rows.find { it.include?(second_hash) }).to include(GateWorld::TITLE)
      expect(rows.find { it.include?(first_hash) }).to include(GateWorld::TITLE)
      expect(rows.index { it.include?(second_hash) }).to be < rows.index { it.include?(first_hash) }
      replay = world.gate("log", first_hash)
      expect(replay.exit_code).to eq 0
      expect(replay.stdout).to include("失敗の中身", "app/fixed")
      expect(world.gate("log", "0000000").exit_code).to eq 1
    end
    it "worktree を消してから読む" do
      side = add_side
      commit_in(side)
      world.git(repo, "worktree", "remove", side)
      expect(world.gate("log").stdout).to include(GateWorld::TITLE, "side")
    end
  end
  requirement "gate は、範囲のファイルにコメントを足すと、check を通さず、足した場所を知らせる" do
    it "承認済みの指定で通し、記録に残し、変わると止める" do
      world.open_plan
      world.write("repo/app/new.rb", "# 足した\nx = 1\n")
      stopped = world.gate("check")
      approved = world.gate("check", "--approve-comments")
      world.write("repo/app/new.rb", "# 足した\n# 増やした\nx = 1\n")
      added = world.gate("check")
      world.write("repo/app/new.rb", "# 別の文\nx = 1\n")
      changed = world.gate("check")
      world.write("repo/app/new.rb", "# 足した\nx = 1\n")
      again = world.gate("check")
      ok = world.gate("ok")
      hash = world.git(repo, "rev-parse", "--short", "HEAD")
      log = world.gate("log", hash)
      expect([stopped.exit_code, approved.exit_code, added.exit_code, changed.exit_code, again.exit_code, ok.exit_code]).to eq [1, 0, 1, 1, 0, 0]
      expect(stopped.output).to include("app/new.rb:1", "# 足した")
      expect(added.output).to include("app/new.rb:2", "# 増やした")
      expect(changed.output).to include("app/new.rb:1", "# 別の文")
      expect(log.stdout).to include("app/new.rb:1", "# 足した")
    end
    it "段で落ちた回は承認しない" do
      world.open_plan
      world.write("repo/app/new.rb", "# 足した\nx = 1\n")
      world.write("repo/doc/out.rb", "# 外\nx = 1\n")
      result = world.gate("check", "--approve-comments")
      expect(result.exit_code).to eq 1
      expect(result.output).to include("outside scope: doc/out.rb")
      expect(JSON.parse(File.read(state_path))["approved_comments"]).to eq []
    end
  end
  requirement "gate は、check で計画とファイルの確認を通ると、.gate の検査とレビューを同時に始める" do
    it "検査とレビューが、お互いの始まりを待って通る" do
      world.write("repo/.gate", "check:\n  - run: touch ../check-started; for i in $(seq 200); do test -e ../review-started && exit 0; sleep 0.05; done; exit 1\n    when: app/**\n")
      open_and_change
      world.before_claude("#{world.awaited('check-started')}\nabort 'no check' unless File.exist?(#{world.path('check-started').inspect})\nFile.write(#{world.path('review-started').inspect}, '')")
      result = world.gate("check")
      expect(result.exit_code).to eq(0), result.output
    end
  end
  requirement "gate は、check で検査とレビューを始めた時と、どちらかが先に終わった時に、まだ終わっていない物の名前を画面に1行で出す" do
    def progress_lines(result) = result.stderr.lines(chomp: true).grep(/\Aprogress /)

    it "検査が先に終わると、レビュー中と出し、記録の画面には残さない" do
      world.write("repo/.gate", "check:\n  - run: touch ../ran\n    when: app/**\n")
      open_and_change
      world.before_claude("200.times { break if File.exist?(#{world.path('ran').inspect}); sleep 0.05 }\nsleep 0.2")
      result = world.gate("check")
      expect(result.exit_code).to eq(0), result.output
      expect(progress_lines(result)).to eq ["progress テスト・レビュー中", "progress レビュー中"]
      expect(attempts.last["screen"]).not_to include("テスト・レビュー中", "レビュー中")
      expect(world.gate("ok").exit_code).to eq 0
      replay = world.gate("log", world.git(repo, "rev-parse", "HEAD").strip).stdout
      expect(replay).not_to include("テスト・レビュー中", "レビュー中")
    end

    it "レビューが先に終わると、テスト中と出す" do
      world.write("repo/.gate", "check:\n  - run: for i in $(seq 200); do grep -q 'gate=テスト中' ../bin/hc.calls 2>/dev/null && exit 0; sleep 0.05; done; exit 1\n    when: app/**\n")
      open_and_change
      result = world.gate("check", env: { "HC_TERMINAL_ID" => "T1" })
      expect(result.exit_code).to eq(0), result.output
      expect(progress_lines(result)).to eq ["progress テスト・レビュー中", "progress テスト中"]
      record = attempts.last["screen"]
      expect(record.lines.grep(/\Aprogress /)).to eq []
      expect(record.lines.grep(/\Achecks/).size).to eq 1
    end
  end

  requirement "gate は、herdr の端末の中では、check の間だけ、まだ終わっていない物の名前を端末の gate のラベルに書き、外す" do
    it "画面と同じ文をラベルに書く" do
      world.fake_command("hc")
      world.write("repo/.gate", "check:\n  - run: touch ../ran\n    when: app/**\n")
      open_and_change
      world.before_claude("200.times { break if File.exist?(#{world.path('ran').inspect}); sleep 0.05 }\nsleep 0.2")
      result = world.gate("check", env: { "HC_TERMINAL_ID" => "T1" })
      expect(result.exit_code).to eq(0), result.output
      expect(world.calls("hc")).to eq [
        %w[label T1 gate=テスト・レビュー中],
        %w[label T1 gate=レビュー中],
        %w[label T1 gate=],
        %w[get T1 --json],
      ]
    end

    it "端末の外では hc を呼ばない" do
      world.write("repo/.gate", "check:\n  - run: touch ../ran\n    when: app/**\n")
      open_and_change
      world.before_claude("200.times { break if File.exist?(#{world.path('ran').inspect}); sleep 0.05 }\nsleep 0.2")
      result = world.gate("check")
      expect(result.exit_code).to eq(0), result.output
      expect(world.calls("hc")).to eq []
    end

    it "検査が落ちても、ラベルを外す" do
      world.fake_command("hc")
      world.write("repo/.gate", "check:\n  - run: \"false\"\n    when: app/**\n")
      open_and_change
      failed = world.gate("check", env: { "HC_TERMINAL_ID" => "T1" })
      expect(failed.exit_code).to eq 1
      expect(world.calls("hc").last(2)).to eq [%w[label T1 gate=], %w[get T1 --json]]
    end

    it "途中で止められても、ラベルを外す" do
      world.fake_command("hc")
      world.write("repo/.gate", "check:\n  - run: kill -INT $PPID\n    when: app/**\n")
      open_and_change
      interrupted = world.gate("check", env: { "HC_TERMINAL_ID" => "T1" })
      expect(interrupted.exit_code).not_to eq 0
      expect(world.calls("hc").last(2)).to eq [%w[label T1 gate=], %w[get T1 --json]]
    end
  end

  requirement "gate は、ラベルを書けなくても、check の合否を変えない" do
    it "書けずに通る回は通り、落ちる回は落ちる" do
      world.fake_command("hc", exit_code: 1)
      world.write("repo/.gate", "check:\n  - run: test ! -e app/fail\n    when: app/**\n")
      open_and_change
      passed = world.gate("check", env: { "HC_TERMINAL_ID" => "T1" })
      expect(passed.exit_code).to eq 0
      expect(passed.output).to include("PASSED")
      expect(world.calls("hc").map(&:last)).to include("gate=テスト・レビュー中", "gate=")
      world.write("repo/app/fail", "")
      failed = world.gate("check", env: { "HC_TERMINAL_ID" => "T1" })
      expect(failed.exit_code).to eq 1
      expect(failed.output).to include("FAILED")
    end
  end

  requirement "gate は、start で開くと、開いたフォルダにいる作業者の端末のラベルを実装中にする" do
    it "同じフォルダで同じリードの作業者だけに付ける" do
      world.fake_hc(terminals: {
        "T1" => {},
        "T9" => { "worktree" => "repo", "lead" => "T1" },
        "T8" => { "worktree" => "other", "lead" => "T1" },
        "T7" => { "worktree" => "repo", "lead" => "T2" },
      })
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      started = world.gate("start", "../app.yml", env: TERMINAL)
      expect(started.exit_code).to eq(0), started.output
      expect(world.hc_labels("T9")).to include("gate" => "実装中")
      expect(world.hc_labels("T8")).to eq("worktree" => "other", "lead" => "T1")
      expect(world.hc_labels("T7")).to eq("worktree" => "repo", "lead" => "T2")
      expect(world.hc_labels("T1")).to eq({})
    end
  end

  requirement "gate は、check が通らずに終わると、同じフォルダにいる作業者の端末のラベルを実装中にする" do
    it "検査が落ちた時に付ける" do
      world.fake_hc(terminals: { "T1" => {}, "T9" => { "worktree" => "repo", "lead" => "T1", "gate" => "" } })
      world.write("repo/.gate", "check:\n  - run: \"false\"\n    when: app/**\n")
      world.open_plan
      world.write("repo/app/a.txt", "changed\n")
      failed = world.gate("check", env: TERMINAL)
      expect(failed.exit_code).to eq 1
      expect(world.hc_labels("T9")).to include("gate" => "実装中")
    end

    it "途中で止められた時に付ける" do
      world.fake_hc(terminals: { "T1" => {}, "T9" => { "worktree" => "repo", "lead" => "T1", "gate" => "" } })
      world.write("repo/.gate", "check:\n  - run: kill -INT $PPID\n    when: app/**\n")
      world.open_plan
      world.write("repo/app/a.txt", "changed\n")
      interrupted = world.gate("check", env: TERMINAL)
      expect(interrupted.exit_code).not_to eq 0
      expect(world.hc_labels("T9")).to include("gate" => "実装中")
    end

    it "作業者の端末から打つと、lead の札の番号で作業者を引く" do
      world.fake_hc(terminals: {
        "T1" => {},
        "T9" => { "worktree" => "repo", "lead" => "T1" },
        "T5" => { "worktree" => "repo", "lead" => "T1" },
        "T6" => { "worktree" => "repo", "lead" => "T2" },
      })
      world.write("repo/.gate", "check:\n  - run: \"false\"\n    when: app/**\n")
      world.open_plan
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check", env: { "HC_TERMINAL_ID" => "T9" }).exit_code).to eq 1
      expect(world.hc_labels("T9")).to include("gate" => "実装中")
      expect(world.hc_labels("T5")).to include("gate" => "実装中")
      expect(world.hc_labels("T6")).to eq("worktree" => "repo", "lead" => "T2")
    end
  end

  requirement "gate は、check が通ると、同じフォルダにいる作業者の端末のラベルを空にする" do
    it "打った端末のラベルを消した後に、作業者の端末を空にする" do
      world.fake_hc(terminals: { "T1" => {}, "T9" => { "worktree" => "repo", "lead" => "T1", "gate" => "実装中" } })
      world.write("repo/.gate", "check:\n  - run: \"true\"\n    when: app/**\n")
      world.open_plan
      world.write("repo/app/a.txt", "changed\n")
      passed = world.gate("check", env: TERMINAL)
      expect(passed.exit_code).to eq(0), passed.output
      expect(world.hc_labels("T9")).to include("gate" => "")
      calls = world.calls("hc")
      expect(calls.index(%w[label T1 gate=])).to be < calls.index(%w[label T9 gate=])
      expect(calls).not_to include(%w[label T1 gate=実装中])
    end
  end

  requirement "gate は、ok か abort で gate が閉じると、同じフォルダにいる作業者の端末のラベルを空にする" do
    it "ok と abort の両方で空にする" do
      world.fake_hc(terminals: { "T1" => {}, "T9" => { "worktree" => "repo", "lead" => "T1" } })
      world.open_plan
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check", env: TERMINAL).exit_code).to eq 0
      world.set_hc_label("T9", "gate", "実装中")
      expect(world.gate("ok", env: TERMINAL).exit_code).to eq 0
      expect(world.hc_labels("T9")).to include("gate" => "")
      expect(world.calls("hc")).not_to include(%w[label T1 gate=実装中])
      world.fake_hc(terminals: { "T1" => {}, "T9" => { "worktree" => "repo", "lead" => "T1", "gate" => "実装中" } })
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      expect(world.gate("start", "../app.yml").exit_code).to eq 0
      expect(world.gate("abort", env: TERMINAL).exit_code).to eq 0
      expect(world.hc_labels("T9")).to include("gate" => "")
      expect(world.calls("hc")).not_to include(%w[label T1 gate=実装中])
    end
  end

  requirement "gate は、リードの端末で gate のコマンドを打っても、リードの端末に実装中を付けない" do
    it "start と check で、リードの端末には付けない" do
      world.fake_hc(terminals: { "T1" => {}, "T9" => { "worktree" => "repo", "lead" => "T1" } })
      world.write("repo/.gate", "check:\n  - run: \"false\"\n    when: app/**\n")
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      expect(world.gate("start", "../app.yml", env: TERMINAL).exit_code).to eq 0
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check", env: TERMINAL).exit_code).to eq 1
      expect(world.calls("hc")).not_to include(%w[label T1 gate=実装中])
      expect(world.hc_labels("T1")["gate"]).to eq ""
    end
  end

  requirement "端末を調べられない時、gate は、ラベルを付けずに、ほかの仕事を続ける" do
    it "引けない時も、書けない時も、start と check と ok の合否を変えない" do
      terminals = { "T1" => {}, "T9" => { "worktree" => "repo", "lead" => "T1" } }
      world.fake_hc(terminals:, broken: %w[get])
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      expect(world.gate("start", "../app.yml", env: TERMINAL).exit_code).to eq 0
      world.write("repo/app/a.txt", "changed\n")
      passed = world.gate("check", env: TERMINAL)
      expect(passed.exit_code).to eq(0), passed.output
      expect(world.hc_labels("T9")).not_to have_key("gate")
      expect(world.gate("ok", env: TERMINAL).exit_code).to eq 0

      world.fake_hc(terminals:, broken: %w[ls])
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      expect(world.gate("start", "../app.yml", env: TERMINAL).exit_code).to eq 0
      world.write("repo/app/a.txt", "changed again\n")
      expect(world.gate("check", env: TERMINAL).exit_code).to eq 0
      expect(world.hc_labels("T9")).not_to have_key("gate")
      expect(world.gate("ok", env: TERMINAL).exit_code).to eq 0

      world.fake_hc(terminals:, broken: %w[label])
      expect(world.gate("plan", "../app.yml").exit_code).to eq 0
      expect(world.gate("start", "../app.yml", env: TERMINAL).exit_code).to eq 0
      expect(world.hc_labels("T9")).not_to have_key("gate")
      world.write("repo/app/a.txt", "changed once more\n")
      expect(world.gate("check", env: TERMINAL).exit_code).to eq 0
      expect(world.hc_labels("T9")).not_to have_key("gate")
    end
  end

  requirement "gate は、足したコメントがある場合も、check で検査とレビューを最後まで流し、全部の結果を出す" do
    it "コメントと検査の失敗と必須の指摘を、1回で全部出す" do
      world.write("repo/.gate", "check:\n  - run: echo 検査失敗; false\n    when: app/**\n")
      world.review_fails!
      open_and_change
      world.write("repo/app/new.rb", "# 足した\nx = 1\n")
      result = world.gate("check")
      expect(result.exit_code).to eq 1
      expect(result.output).to include("app/new.rb:1", "検査失敗", "required finding: F1")
    end
  end
  requirement "gate は、検査が落ちた場合も、check でレビューの結果を出す" do
    it "レビューの合格を出し、回数に数えない" do
      world.write("repo/.gate", "check:\n  - run: \"false\"\n    when: app/**\n")
      open_and_change
      result = world.gate("check")
      expect(result.exit_code).to eq 1
      expect(result.output).to include("✗ false", "review   ✓ pass", "not counted")
      expect(attempts.map { it["failed"] }).to eq [false]
    end
    it "レビューも落ちた回は数える" do
      world.write("repo/.gate", "check:\n  - run: \"false\"\n    when: app/**\n")
      world.review_fails!
      open_and_change
      expect(world.gate("check").output).to include("attempt 1 of 3")
      expect(attempts.map { it["failed"] }).to eq [true]
    end
  end
  requirement "gate は、check の画面に、検査の結果、レビューの結果の順に出す" do
    it "レビューが先に終わっても、検査を先に出す" do
      world.write("repo/.gate", "check:\n  - run: for i in $(seq 200); do test -e ../reviewed && exit 0; sleep 0.05; done; exit 1\n    when: app/**\n")
      open_and_change
      world.before_claude("at_exit { File.write(#{world.path('reviewed').inspect}, '') }")
      result = world.gate("check")
      expect(result.exit_code).to eq(0), result.output
      lines = result.stderr.lines
      expect(lines.index { it.include?("✓ for i in") }).to be < lines.index { it.start_with?("review ") }
    end
  end
  requirement "gate は、check で計画と差分を review に渡して呼ぶ" do
    it "渡して呼ぶ" do
      world.plan("app.yml", purpose: "甲", spec: "乙", design: "丙")
      open_and_change
      expect(world.gate("check").exit_code).to eq 0
      expect(world.read("ai/first.prompt")).to include("purpose: 甲", "+++ b/app/a.txt", "+changed")
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
    end
  end
  requirement "gate は、下のフォルダや worktree の下から打っても、先頭と同じに動き、状態と索引を worktree の git フォルダに置く" do
    it "同じに動く" do
      app = File.join(repo, "app")
      open_and_change
      expect(world.gate("check", at: app).exit_code).to eq 0
      expect(world.gate("ok", at: app).exit_code).to eq 0
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
      side = add_side
      expect(world.gate("plan", "../../app.yml", at: File.join(side, "app")).exit_code).to eq 0
      expect(world.gate("start", "../app.yml", at: repo).exit_code).to eq 0
      expect(world.gate("abort").exit_code).to eq 0
      expect(world.gate("start", "../../app.yml", at: File.join(side, "app")).exit_code).to eq 0
      expect(File.exist?(File.join(repo, ".git/worktrees/side/gate.json"))).to be true
      expect(Dir[File.join(repo, ".git/gate/plan-reviews/*.json")]).not_to be_empty
      expect(Dir[File.join(repo, ".git/worktrees/side/gate/plan-reviews/*.json")]).to be_empty
      world.write("side/app/a.txt", "side changed\n")
      expect(world.gate("check", at: File.join(side, "app")).exit_code).to eq 0
      expect(world.gate("ok", at: File.join(side, "app")).exit_code).to eq 0
      expect(world.git(side, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
      expect(File.exist?(File.join(repo, ".git/gate/log.jsonl"))).to be true
      expect(File.exist?(File.join(repo, ".git/worktrees/side/gate/log.jsonl"))).to be false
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
    it "check の途中でファイルを書き換えて元に戻しても、コミットしない" do
      world.write("repo/.gate", "check:\n  - run: test -e ../checked || printf late >> app/a.txt; touch ../checked\n    when: app/**\n")
      open_and_change
      fake = File.read(world.path("bin/fake-claude"))
      world.mark_first_confirmation(after: "checked")
      world.before_claude("#{world.awaited('confirmed')}\nFile.write(#{File.join(repo, 'app/a.txt').inspect}, \"changed\\n\")")
      changed = world.gate("check")
      expect(changed.exit_code).to eq 1
      expect(changed.stderr).to include("files changed during check (run gate check again)")
      stopped = world.gate("ok")
      expect(stopped.exit_code).to eq 1
      expect(world.git(repo, "log", "--format=%s")).to eq "first"
      world.write("bin/fake-claude", fake, executable: true)
      File.delete(world.path("ai/first.prompt"))
      expect(world.gate("check").exit_code).to eq 0
      expect(File.exist?(world.path("ai/first.prompt"))).to be true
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
  requirement "gate は、削除・移動・フォルダからリンクへの置き換えを、見せた差分のままコミットする" do
    it "そのままコミットする" do
      world.open_plan
      File.delete(File.join(repo, "app/a.txt"))
      world.git(repo, "rm", "-q", "app/b.txt")
      world.git(repo, "mv", "app/c.txt", "app/d.txt")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "show", "--name-status", "--format=").lines(chomp: true).sort).to eq ["D\tapp/a.txt", "D\tapp/b.txt", "R100\tapp/c.txt\tapp/d.txt"]
      expect(world.git(repo, "status", "--short")).to eq ""
      world.open_plan("../shared.yml")
      FileUtils.mkdir_p(File.join(repo, "shared"))
      world.git(repo, "mv", "doc", "shared/doc")
      File.symlink("shared/doc", File.join(repo, "doc"))
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "show", "--name-status", "--format=").lines(chomp: true).sort).to eq ["A\tdoc", "R100\tdoc/readme.txt\tshared/doc/readme.txt"]
      expect(world.git(repo, "status", "--short")).to eq ""
    end
  end
  requirement "gate は、abort すると、レビューまで進んだ回だけ記録に残し、作業フォルダの変更は残す" do
    it "記録して変更を残す" do
      open_and_change
      expect(world.gate("abort").exit_code).to eq 0
      expect(world.gate("log").stdout).not_to include(GateWorld::TITLE)
      world.open_plan
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("abort").exit_code).to eq 0
      expect(world.gate("log").stdout).to include(GateWorld::TITLE)
      expect(world.git(repo, "status", "--short")).to include("app/a.txt")
    end
  end
  requirement "gate は、どのコマンドでも -h か --help を渡すと、使い方を出し、計画もコミットも変えずに 0 で終わる" do
    it "使い方を出す" do
      open_and_change
      expect(world.gate("check").exit_code).to eq 0
      head = world.git(repo, "rev-parse", "HEAD")
      [%w[start -h], %w[check --help], %w[ok --help], %w[abort -h], %w[log --help], %w[merge -h], %w[merge --help], %w[before-push --help]].each do |args|
        result = world.gate(*args)
        expect([args, result.exit_code, result.stderr]).to eq [args, 0, ""]
        expect(result.stdout).to include("usage: gate plan <plan.yml>")
      end
      expect(world.git(repo, "rev-parse", "HEAD")).to eq head
      expect(world.gate("ok").exit_code).to eq 0
      none = world.gate("merge")
      two = world.gate("merge", "a", "b")
      expect([none.exit_code, two.exit_code]).to eq [1, 1]
      expect(none.stderr).to include("usage: gate merge <branch>")
      expect(two.stderr).to include("usage: gate merge <branch>")
    end
  end
  requirement "gate は、tests で .gate のコマンドごとに、glob と当たるファイルの数を書いた順に出す" do
    it "同じコマンドを1回にまとめ、当たらないファイルを上のフォルダごとに多い順で出し、下のフォルダでも同じに出す" do
      world.write("repo/.gate", <<~YAML)
        check:
          - run: run-app
            when:
              - app/**
              - app/a.txt
          - run: run-doc
            when: doc/**
      YAML
      world.write("repo/zz/one", "")
      world.write("repo/zz/two", "")
      world.git(repo, "add", "zz")
      world.write("repo/app/untracked.txt", "")
      top = world.gate("tests")
      below = world.gate("tests", at: File.join(repo, "app"))
      expect([top.exit_code, below.exit_code, below.stdout]).to eq [0, 0, top.stdout]
      expect(top.stdout).to eq <<~TEXT
        repo · .gate

        gate check, when these files change
          run-app     3 files
            app/**
            app/a.txt
          run-doc     1 file
            doc/**

        no test for 3 of 7 files
          zz/ 2
          parts/ 1
      TEXT
    end
    it "merge の競合中も、ファイルを1回ずつ数える" do
      world.write("repo/.gate", "check:\n  - run: run-app\n    when: app/**\n")
      world.git(repo, "checkout", "-q", "-b", "other")
      world.write("repo/app/a.txt", "theirs\n")
      world.git(repo, "commit", "-q", "-a", "-m", "theirs")
      world.git(repo, "checkout", "-q", "-")
      world.write("repo/app/a.txt", "ours\n")
      world.git(repo, "commit", "-q", "-a", "-m", "ours")
      world.run(["git", "merge", "other"], env: world.env, chdir: repo)
      expect(world.git(repo, "status", "--short")).to include("UU app/a.txt")
      expect(world.gate("tests").stdout).to include("run-app     3 files", "no test for 2 of 5 files")
    end
    it "gate before-push と gate merge のコマンドを分けて出す" do
      prepare_merge
      result = world.gate("tests")
      expect(result.stdout).to include("gate before-push\n  harness/test/run\n  scripts/run_tests.rb\n", "gate merge\n  before main  the check lines above, only when the content changed since gate check\n  after main   wt rm\n")
    end
    it "push の before と merge の after が1つの文字列でも読む" do
      world.write("repo/.gate", "push:\n  before: echo one\nmerge:\n  after: echo two\n")
      result = world.gate("tests")
      expect(result.stdout).to include("gate before-push\n  echo one\n", "after main   echo two\n")
    end
  end

  requirement "gate は、.gate が無いと、tests で、テストが流れないことと行の書き方を出す" do
    it "出して 0 で終わる" do
      result = world.gate("tests")
      expect(result.exit_code).to eq 0
      expect(result.stdout).to include("repo · no .gate", "only the comment check and the review", "No test runs", "check:", "- run: <command>", "when: <files>")
    end
  end

  requirement "gate は、.gate の check の when が並びなら、当たるファイルをまとめて GATE_FILES に渡して流す" do
    it "並びのどれに当たるファイルも渡す" do
      world.plan("app.yml", scope: %w[app/** doc/**])
      world.write("repo/.gate", <<~'YAML')
        check:
          - run: printf '%s\n' "$GATE_FILES" > ../files
            when:
              - app/**
              - doc/**
      YAML
      open_and_change
      world.write("repo/doc/readme.txt", "memo\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.read("files").lines(chomp: true).sort).to eq %w[app/a.txt doc/readme.txt]
    end
  end

  requirement "gate は、.gate が読めないか決めた名前のほかの名前があると、コマンドを流さず直す所を1行で断る" do
    it "check で、YAML として読めない .gate ではレビューも始めない" do
      world.write("repo/.gate", "check: [\n")
      open_and_change
      result = world.gate("check")
      expect([result.exit_code, result.stderr.lines.size]).to eq [1, 1]
      expect(result.stderr).to include(".gate", "invalid YAML")
      expect([File.exist?(world.path("ran")), File.exist?(world.path("ai/first.prompt"))]).to eq [false, false]
    end
    it "名前が違う所を、入っている所の名前で出す" do
      cases = {
        "app/** touch ../ran\n" => ["expected a mapping", "check, merge, push"],
        "false\n" => ["expected a mapping", "check, merge, push"],
        "runs:\n  - run: touch ../ran\n" => ['unknown key "runs"', "check, merge, push"],
        "check:\n  - run: touch ../ran\n    when: app/**\n    if: x\n" => ['unknown key "if"', "check item 1", "run, when"],
        "merge:\n  before: touch ../ran\n" => ['unknown key "before"', "merge", "after"],
        "push:\n  after: touch ../ran\n" => ['unknown key "after"', "push", "before"],
      }
      cases.each do |text, pieces|
        world.write("repo/.gate", text)
        result = world.gate("before-push")
        expect([result.exit_code, result.stderr.lines.size]).to eq [1, 1]
        expect(result.stderr).to include(*pieces)
        expect(File.exist?(world.path("ran"))).to be false
      end
    end
    it "check で名前が違うと、コマンドもレビューも流さない" do
      world.write("repo/.gate", "check:\n  - run: touch ../ran\n    when: app/**\n    bad: x\n")
      open_and_change
      result = world.gate("check")
      expect([result.exit_code, result.stderr.lines.size]).to eq [1, 1]
      expect(result.stderr).to include('unknown key "bad"', "check item 1")
      expect([File.exist?(world.path("ran")), File.exist?(world.path("ai/first.prompt"))]).to eq [false, false]
    end
    it "重なったキーや2つ目の文書や許されない値も断る" do
      cases = {
        "check:\n  - run: touch ../ran\n    when: app/**\ncheck:\n  - run: touch ../ran\n    when: app/**\n" => ['duplicate key "check"', "line 4"],
        "check:\n  - run: touch ../ran\n    when: app/**\n    when: doc/**\n" => ['duplicate key "when"', "line 4"],
        "push:\n  before: \"true\"\npush:\n  before: touch ../ran\n" => ['duplicate key "push"', "line 3"],
        "check:\n  - run: touch ../ran\n    when: app/**\n<<: {check: []}\n" => ["merge key", "line 4"],
        "check:\n  - run: touch ../ran\n    when: app/**\n    <<: {when: doc/**}\n" => ["merge key", "line 4"],
        "check: []\n---\ncheck:\n  - run: touch ../ran\n    when: app/**\n" => ["multiple documents", "line 2"],
        "check:\n  - run: touch ../ran\n    when: *Makefile\n" => ["invalid YAML", "Alias"],
        "check:\n  - run: 2026-01-01\n    when: app/**\n" => ["invalid YAML", "Date"],
      }
      cases.each do |text, pieces|
        world.write("repo/.gate", text)
        result = world.gate("before-push")
        expect([result.exit_code, result.stderr.lines.size]).to eq [1, 1]
        expect(result.stderr).to include(*pieces)
        expect(File.exist?(world.path("ran"))).to be false
      end
    end
  end

  requirement "gate は、check で流した検査の下に、当たったファイルと、通った時は出力の最後の1行を出す" do
    def screen = world.gate("check").stderr
    before { world.plan("app.yml", scope: %w[app/** doc/**]) }

    it "3つまでは全部、当たらないファイルは名前を出して、通す" do
      world.write("repo/.gate", "check:\n  - run: printf 'first\\n\\033[32m2 passed\\033[0m\\n\\n'\n    when: app/**\n")
      open_and_change
      %w[b c].each { world.write("repo/app/#{it}.txt", "new\n") }
      world.write("repo/doc/readme.txt", "memo\n")
      result = world.gate("check")
      expect(result.exit_code).to eq 0
      lines = result.stderr.lines(chomp: true)
      from = lines.index { it.include?("✓ printf") }
      expect(lines[from + 1, 3]).to eq ["             app/a.txt, app/b.txt, app/c.txt", "             2 passed", "         – no test for doc/readme.txt"]
    end

    it "4つ以上は、3つの名前と残りの数を出し、落ちた時は出力を全部出す" do
      world.write("repo/.gate", "check:\n  - run: printf 'first\\nlast\\n'; false\n    when: app/**\n")
      open_and_change
      %w[b c d].each { world.write("repo/app/#{it}.txt", "new\n") }
      expect(screen.lines(chomp: true)).to include("             app/a.txt, app/b.txt, app/c.txt and 1 more", "             first", "             last", "             exit 1")
    end

    it ".gate が無い時は、テストが流れないことを1行で出して、通す" do
      open_and_change
      result = world.gate("check")
      expect(result.exit_code).to eq 0
      expect(result.stderr).to include("– no .gate, so no test runs")
      expect(result.stderr).not_to include("no test for")
    end
  end

  def list_file = world.path("docs/plans/topic.md")
  def list_text = File.read(list_file, encoding: "UTF-8")
  def write_list(*rows) = world.write("docs/plans/topic.md", ["# 題", "", "- [ ] 1-1 順番の外", "", "## 順番", "", "### 1. まとまり", "", *rows, "", "## 次の作業", "", "- [ ] 1-2 順番の外", ""].join("\n"))
  def title_of(number) = "題 #{number.tr('-', '.')}"
  def commit_plan(side, number, content: "#{number}\n")
    file = "docs/plans/topic/#{number}-a.yml"
    world.plan(file, title: title_of(number))
    expect(world.open_plan("../#{file}", at: side).exit_code).to eq 0
    world.write("side/app/a.txt", content)
    expect(world.gate("check", at: side).exit_code).to eq 0
    expect(world.gate("ok", at: side).exit_code).to eq 0
  end
  def side_to_merge
    world.git(repo, "checkout", "-q", "-b", "trunk")
    prepare_merge
    add_side
  end
  def hash_of(number) = world.git(repo, "log", "--format=%h", "--fixed-strings", "--grep=#{title_of(number)}")
  def merge_cleaned
    result = world.gate("merge", "side")
    expect([result.exit_code, world.read("wt.ran")]).to eq [0, "rm side\n"]
    result.stdout
  end
  requirement "gate は、merge で取り込むと、一覧の同じ番号の行に、印と取り込んだ後のハッシュを付ける" do
    it "rebase の後のハッシュを添えて知らせ、ほかの行は変えない" do
      side = side_to_merge
      commit_plan(side, "1-1")
      world.git(repo, "commit", "-q", "--allow-empty", "-m", "ahead")
      before_rebase = world.git(side, "log", "-1", "--format=%h")
      write_list("- [ ] 1-10 似た番号 — 説明", "- [ ] 1-1 作る — 説明", "- [ ] 1-2 次 — 説明")
      before = list_text
      out = merge_cleaned
      expect(hash_of("1-1")).not_to eq before_rebase
      expect(list_text).to eq before.sub("- [ ] 1-1 作る — 説明", "- [x] 1-1 作る — 説明（#{hash_of('1-1')}）")
      expect(out).to include("ticked: 1-1 in #{list_file}\n")
    end
    it "計画が2つあれば、2つの行にそれぞれのハッシュを付ける" do
      side = side_to_merge
      commit_plan(side, "1-1")
      commit_plan(side, "1-2")
      write_list("- [ ] 1-1 作る", "- [ ] 1-2 次")
      merge_cleaned
      expect(list_text).to include("- [x] 1-1 作る（#{hash_of('1-1')}）\n- [x] 1-2 次（#{hash_of('1-2')}）\n")
    end
    it "同じ計画のコミットが2つあれば、後のハッシュを付ける" do
      side = side_to_merge
      commit_plan(side, "1-1")
      commit_plan(side, "1-1", content: "again\n")
      write_list("- [ ] 1-1 作る")
      merge_cleaned
      expect(list_text).to include("- [x] 1-1 作る（#{world.git(repo, 'log', '-1', '--format=%h')}）\n")
    end
  end
  requirement "gate は、list-format.md の見本の行を merge で取り込むと、見本の行のチェックを付ける" do
    it "見本の行にチェックとハッシュを付ける" do
      side = side_to_merge
      commit_plan(side, "3-2")
      commit_plan(side, "3-3")
      sample = File.read(File.expand_path("../../skills/write-plan/list-format.md", __dir__), encoding: "UTF-8")
      world.write("docs/plans/topic.md", sample)
      merge_cleaned
      expect(list_text.lines.grep(/\A- \[.\] 3-[23] /)).to eq [
        "- [x] 3-2 進んでいる作業の題 — 進んでいることが分かる説明（#{hash_of('3-2')}）\n",
        "- [x] 3-3 まだの作業の題 — 次にすることが分かる説明（#{hash_of('3-3')}）\n",
      ]
    end
  end
  requirement "gate は、merge で印を付ける行が無いと、一覧を変えずに取り込み、付けなかった計画を出す" do
    it "番号の行が一覧に無い" do
      side = side_to_merge
      commit_plan(side, "1-1")
      write_list("- [ ] 1-10 似た番号")
      before = list_text
      expect(merge_cleaned).to include("not ticked: #{world.path('docs/plans/topic/1-1-a.yml')} (no line 1-1 in #{list_file})\n")
      expect(list_text).to eq before
    end
    it "一覧の md が無い" do
      side = side_to_merge
      commit_plan(side, "1-1")
      expect(merge_cleaned).to match(/^not ticked: .*1-1-a\.yml \(No such file.*topic\.md\)$/)
      expect(File.exist?(list_file)).to be false
    end
  end
  requirement "gate は、merge で行がもう済みなら、一覧を変えない" do
    it "一覧を変えず、何も知らせない" do
      side = side_to_merge
      commit_plan(side, "1-1")
      write_list("- [x] 1-1 作る（abc1234）")
      before = list_text
      expect(merge_cleaned).not_to include("ticked")
      expect(list_text).to eq before
    end
  end
  requirement "gate は、merge で一覧に書き込めないと、理由を出して後片付けまで進め、成功で終わる" do
    it "理由を1行で出す" do
      side = side_to_merge
      commit_plan(side, "1-1")
      write_list("- [ ] 1-1 作る")
      File.chmod(0o444, list_file)
      expect(merge_cleaned).to match(/^not ticked: .*1-1-a\.yml \(Permission denied.*topic\.md\)$/)
      expect(list_text).to include("- [ ] 1-1 作る\n")
    end
  end
  requirement "gate は、merge が main に入る前に止まると、一覧を変えない" do
    it "一覧を変えない" do
      side = side_to_merge
      commit_plan(side, "1-1")
      move_main
      write_list("- [ ] 1-1 作る")
      before = list_text
      world.write("fail", "")
      expect(world.gate("merge", "side").exit_code).to eq 1
      expect(list_text).to eq before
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
    it "ブランチの .gate に行が無くても、取り込む先の .gate の行を流す" do
      world.git(repo, "checkout", "-q", "-b", "trunk")
      prepare_merge
      side = add_side
      world.write("side/.gate", "")
      world.git(side, "commit", "-q", "-am", "no lines")
      commit_in(side)
      move_main
      result = world.gate("merge", "side")
      expect(result.exit_code).to eq 0
      expect(checked_files).to eq ".gate\napp/a.txt\n"
      expect(world.read("wt.ran")).to eq "rm side\n"
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
    end
    it "先のコミットが無ければ進まない" do
      world.git(repo, "checkout", "-q", "-b", "trunk")
      prepare_merge
      side = add_side
      result = world.gate("merge", "side")
      expect(result.exit_code).to eq 1
      expect(File.read(merge_log)).to include("no commits ahead of trunk")
      expect(world.git(repo, "log", "--format=%s")).to eq "tests\nfirst"
      expect(Dir.exist?(side)).to be true
    end
  end
  requirement "gate は、rebase した後の中身が check を通した時と同じ場合、merge で検査を流さずに取り込む" do
    it "中身の変わらないコミットが main に増えても、流さない" do
      prepare_merge
      side = add_side
      commit_in(side)
      world.git(repo, "commit", "-q", "--allow-empty", "-m", "ahead")
      forget_checks
      world.write("fail", "")
      expect(world.gate("merge", "side").exit_code).to eq 0
      expect([checked_files, File.exist?(world.path("ran"))]).to eq ["", false]
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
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
    it "通った後に中断した check の中身は、検査済みにしない" do
      prepare_merge(rules: "#{CHECK_ON_MERGE}  - run: test ! -e ../interrupt || kill -INT $PPID\n    when: app/**\n")
      side = add_side
      open_and_change(at: side)
      expect(world.gate("check", at: side).exit_code).to eq 0
      world.write("side/app/a.txt", "unchecked\n")
      world.write("interrupt", "")
      expect(world.gate("check", at: side).exit_code).not_to eq 0
      File.delete(world.path("interrupt"))
      world.write("side/app/a.txt", "changed\n")
      expect(world.gate("ok", at: side).exit_code).to eq 0
      world.write("side/app/a.txt", "unchecked\n")
      world.git(side, "commit", "-q", "-am", "by hand")
      forget_checks
      expect(world.gate("merge", "side").exit_code).to eq 0
      expect(checked_files).to eq "app/a.txt\n"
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
  requirement "gate は、before-push で、.gate の push の before のコマンドを順に全部流し、最後に合否と今のコミットのハッシュを出す" do
    def last_line(result) = result.stdout.lines(chomp: true).last
    it "通る" do
      prepare_merge
      result = world.gate("before-push")
      expect([result.exit_code, world.read("ran")]).to eq [0, "harness\nscripts\n"]
      expect(last_line(result)).to eq "✓ passed · #{world.git(repo, 'rev-parse', '--short', 'HEAD')}"
    end
    it "前の行が落ちても残りを流す" do
      prepare_merge
      world.write("fail", "")
      result = world.gate("before-push")
      expect([result.exit_code, world.read("ran")]).to eq [1, "harness\nscripts\n"]
      expect(result.stdout).to include("1 spec failed")
      expect(last_line(result)).to eq "✗ failed: harness/test/run · #{world.git(repo, 'rev-parse', '--short', 'HEAD')}"
    end
  end
  requirement "未コミットか未追跡の変更がある場合、gate は、before-push の最後の行に変更の名前も出し、合否は変えない" do
    it "名前を出して通し、落ちた時も名前を出す" do
      prepare_merge
      world.write("repo/app/a.txt", "dirty\n")
      world.write("repo/memo.txt", "memo\n")
      hash = world.git(repo, "rev-parse", "--short", "HEAD")
      passed = world.gate("before-push")
      world.write("fail", "")
      failed = world.gate("before-push")
      expect([passed.exit_code, failed.exit_code]).to eq [0, 1]
      expect(passed.stdout.lines(chomp: true).last).to eq "✓ passed · #{hash} · uncommitted: app/a.txt, memo.txt"
      expect(failed.stdout.lines(chomp: true).last).to eq "✗ failed: harness/test/run · #{hash} · uncommitted: app/a.txt, memo.txt"
    end
  end
  requirement "gate は、.gate に push の before が無い場合、merge も before-push も断り、理由を1行で出す" do
    it "何も流さずに断る" do
      prepare_merge
      side = add_side
      commit_in(side)
      world.write("repo/.gate", "merge:\n  after: wt rm\n")
      results = [world.gate("merge", "side"), world.gate("before-push")]
      expect(results.map { [it.exit_code, it.stderr] }).to eq [[1, "gate: no push.before command in .gate, nothing to run\n"]] * 2
      expect(world.git(repo, "log", "--format=%s")).to eq "tests\nfirst"
      expect(File.exist?(world.path("ran"))).to be false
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

  def stage_in_main(file, content)
    world.write("repo/#{file}", content)
    world.git(repo, "add", file)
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

  requirement "gate は、merge で、ステージした変更があり、別のファイルなら、ステージしたまま取り込む" do
    it "別のファイルのステージを残して取り込む" do
      result = merge_into_dirty_main do
        stage_in_main("app/b.txt", "staged\n")
        world.write("repo/app/b.txt", "later\n")
      end
      expect([result.exit_code, last_subject]).to eq [0, GateWorld::TITLE]
      expect(world.git(repo, "show", ":app/b.txt")).to eq "staged"
      expect(world.read("repo/app/b.txt")).to eq "later\n"
    end

    it "git add -N のファイルを残して取り込む" do
      result = merge_into_dirty_main do
        world.write("repo/app/new.txt", "new\n")
        world.git(repo, "add", "-N", "app/new.txt")
      end
      expect([result.exit_code, last_subject]).to eq [0, GateWorld::TITLE]
      expect(world.git(repo, "diff", "--name-only", "--diff-filter=A")).to eq "app/new.txt"
      expect(world.read("repo/app/new.txt")).to eq "new\n"
    end
  end

  requirement "gate は、merge で、ステージした変更があり、同じファイルなら、何も変えず、名前を出して止まる" do
    it "同じファイルのステージがあると止まる" do
      result = merge_into_dirty_main { stage_in_main("app/a.txt", lines_with(10 => "mine")) }
      expect([result.exit_code, last_subject]).to eq [1, "tests"]
      expect(File.read(merge_log)).to include("app/a.txt")
      expect(world.git(repo, "show", ":app/a.txt")).to eq lines_with(10 => "mine").strip
      expect(world.read("repo/app/a.txt")).to eq lines_with(10 => "mine")
    end
  end

  requirement "gate は、merge で流す検査と merge.after のコマンドを、取り込みを始めた時点の main の .gate から最後まで使う" do
    it "最後まで使う" do
      world.git(repo, "checkout", "-q", "-b", "trunk")
      prepare_merge
      side = add_side
      commit_in(side)
      move_main
      world.write("repo/.gate", <<~'YAML')
        check:
          - run: >-
              printf 'merge:\n  after: wt changed\npush:\n  before: true\n' > ../repo/.gate
            when: app/**
        push:
          before: "true"
        merge:
          after: wt rm
      YAML
      result = world.gate("merge", "side")
      expect(result.exit_code).to eq 0
      expect(world.read("wt.ran")).to eq "rm side\n"
    end
  end
  requirement "gate は、知らないコマンドか違う引数に、使い方の1行を出して失敗し、コミットも計画を閉じることも検査もしない" do
    it "使い方の1行を出して失敗する" do
      open_and_change
      head = world.git(repo, "rev-parse", "HEAD")
      unknown = world.gate("unknown")
      check = world.gate("check", "--unknown")
      log = world.gate("log", "a", "b")
      expect([unknown.exit_code, unknown.stderr]).to eq [1, "gate: usage: gate plan|start|check|ok|abort|log|merge|before-push|tests|end-planning (gate --help)\n"]
      expect([check.exit_code, check.stderr]).to eq [1, "gate: usage: gate check [--approve-comments]\n"]
      expect([log.exit_code, log.stderr]).to eq [1, "gate: usage: gate log [<commit>]\n"]
      expect(attempts).to eq []
      expect(File.exist?(world.path("ai/first.prompt"))).to be false
      expect(world.gate("check").exit_code).to eq 0
      ok = world.gate("ok", "-m", "msg")
      abort_plan = world.gate("abort", "now")
      expect([ok.exit_code, ok.stderr, abort_plan.exit_code, abort_plan.stderr]).to eq [1, "gate: usage: gate ok\n", 1, "gate: usage: gate abort\n"]
      expect(world.git(repo, "rev-parse", "HEAD")).to eq head
      expect(world.gate("ok").exit_code).to eq 0
    end
  end
  requirement "gate は、計画の範囲か設計が変わると、check で知らせて通す" do
    it "知らせて通す" do
      open_and_change
      world.plan("app.yml", scope: %w[app/** b/**], design: "設計2")
      world.write("repo/b/y", "new\n")
      result = world.gate("check")
      expect(result.exit_code).to eq 0
      expect(result.output).to include("· scope changed", "· design changed", "2 in scope")
    end
  end
  requirement "gate は、計画の題か目的か仕様が変わったか計画が読めないと、check で止める" do
    it "止める" do
      open_and_change
      results = [["title", "別の題"], ["purpose", "別の目的"], ["spec", "別の仕様"]].map do |field, value|
        world.plan("app.yml", field.to_sym => value)
        world.gate("check")
      end
      world.plan("app.yml")
      File.delete(world.path("app.yml"))
      results << world.gate("check")
      world.write("app.yml", "title: [\n")
      results << world.gate("check")
      expect(results.map(&:exit_code)).to eq [1] * 5
      expect(results.first(3).map(&:output)).to all(include("plan", "✗"))
      expect(results[3].output).to include("plan file is gone", world.path("app.yml"))
      expect(results[4].output).to include("malformed")
    end
  end
  requirement "gate は、レビューが実行できない時は、不合格の回数に数えない" do
    it "数えない" do
      open_and_change
      world.write("ai/first.fail", "broken\n")
      results = 4.times.map { world.gate("check") }
      expect(results.map(&:exit_code)).to eq [1, 1, 1, 1]
      expect(results.last.output).to include("review could not run", "broken")
      expect(results.last.stderr).not_to include("look at the plan again")
      expect(attempts.map { it.values_at("reviewed", "failed") }).to eq [[true, false]] * 4
      expect(world.gate("abort").exit_code).to eq 0
      expect(world.gate("log").stdout).to include(GateWorld::TITLE)
    end
  end
  requirement "gate は、abort して同じ計画で開き直しても、前の回の指摘をレビューに渡す" do
    it "前の回の指摘を渡す" do
      open_and_change
      world.review_fails!
      expect(world.gate("check").exit_code).to eq 1
      expect(world.gate("abort").exit_code).to eq 0
      expect(world.open_plan.exit_code).to eq 0
      world.write("ai/first.json", { findings: [] }.to_json)
      world.write("ai/confirm.json", { decisions: [], previous: [{ finding: "F1", fixed: true, reason: "直した" }] }.to_json)
      result = world.gate("check")
      expect(result.exit_code).to eq 0
      expect(world.read("ai/confirm.prompt")).to include("前の回の必須の指摘", "読めない")
      expect(result.output).to include("previous finding F1", "fixed", "直した")
    end
  end
  requirement "gate は、前の回の後にコミットが増えると、前の回の指摘を渡さず、今のコミットとの差を全部レビューに渡す" do
    it "全部渡す" do
      open_and_change
      world.review_fails!
      expect(world.gate("check").exit_code).to eq 1
      world.write("repo/parts/clock/clock", "from main\n")
      world.git(repo, "commit", "-q", "-m", "main moved", "parts/clock/clock")
      world.write("ai/first.json", { findings: [] }.to_json)
      expect(world.gate("check").exit_code).to eq 0
      expect(world.read("ai/first.prompt")).to include("+changed")
      expect(world.read("ai/first.prompt")).not_to include("from main", "前の回の必須の指摘")
    end
  end
  requirement "gate は、前の回の指摘が直ったかを、1件1行で出す" do
    it "1件1行で出す" do
      world.write("ai/first.json", { findings: [
        { file: "app/a.txt", line: 1, text: "甲" },
        { file: "app/b.txt", line: 1, text: "乙" },
      ] }.to_json)
      world.write("ai/confirm.json", { decisions: [
        { finding: "F1", scene: "見る", trace: [{ file: "app/a.txt", line: 1, quote: "changed" }], reason: "r1", required: true },
        { finding: "F2", scene: "見る", trace: [{ file: "app/b.txt", line: 1, quote: "changed" }], reason: "r2", required: true },
      ] }.to_json)
      open_and_change
      world.write("repo/app/b.txt", "changed\n")
      expect(world.gate("check").exit_code).to eq 1
      world.write("ai/first.json", { findings: [] }.to_json)
      world.write("ai/confirm.json", { decisions: [], previous: [
        { finding: "F1", fixed: true, reason: "直した" },
        { finding: "F2", fixed: false, reason: "残る" },
      ] }.to_json)
      world.write("repo/app/a.txt", "changed again\n")
      world.write("repo/app/b.txt", "changed again\n")
      result = world.gate("check")
      lines = result.output.lines(chomp: true).select { it.include?("previous finding") }
      expect(lines.size).to eq 2
      expect(lines.find { it.include?("甲") }).to include("fixed", "直した")
      expect(lines.find { it.include?("甲") }).not_to include("not fixed")
      expect(lines.find { it.include?("乙") }).to include("not fixed", "残る")
    end
  end
  requirement "gate は、レビューが任意の指摘を残して合格すると、場所と文と理由を1件1行で出し、記録の画面にも残す" do
    it "1件1行で出す" do
      world.write("ai/first.json", { findings: [{ file: "app/a.txt", line: 1, text: "甲" }, { file: "app/a.txt", line: 2, text: "乙\n  丙" }] }.to_json)
      world.write("ai/confirm.json", { decisions: [
        { finding: "F1", scene: "", trace: [], reason: "r1", required: false },
        { finding: "F2", scene: "", trace: [], reason: "r2\r\nr3", required: false },
      ] }.to_json)
      open_and_change
      result = world.gate("check")
      expect(result.exit_code).to eq 0
      lines = result.output.lines(chomp: true).map(&:strip).grep(/optional finding/)
      expect(lines).to eq ["optional finding: F1 (app/a.txt:1) 甲 (r1)", "optional finding: F2 (app/a.txt:2) 乙 丙 (r2 r3)"]
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.gate("log", world.git(repo, "rev-parse", "HEAD").strip).stdout).to include(*lines)
    end
  end
  requirement "gate は、任意の指摘が無く合格すると、レビューの行に合格だけを出す" do
    it "合格だけを出す" do
      open_and_change
      result = world.gate("check")
      expect(result.output).to match(/^review   ✓ pass\n\n✓ PASSED/)
    end
  end
  requirement "gate は、レビューが不合格の時は、任意の指摘を出さない" do
    it "出さない" do
      world.write("ai/first.json", { findings: [{ file: "app/a.txt", line: 1, text: "甲" }, { file: "app/a.txt", line: 1, text: "乙" }] }.to_json)
      world.write("ai/confirm.json", { decisions: [
        { finding: "F1", scene: "見る", trace: [{ file: "app/a.txt", line: 1, quote: "changed" }], reason: "r1", required: true },
        { finding: "F2", scene: "", trace: [], reason: "r2", required: false },
      ] }.to_json)
      open_and_change
      result = world.gate("check")
      expect(result.exit_code).to eq 1
      expect(result.output).to include("required finding: F1")
      expect(result.output).not_to include("optional finding")
    end
  end
  requirement "gate は、計画かファイルの確認が落ちた場合、check で検査もレビューも始めない" do
    it "どちらも始めない" do
      world.write("repo/.gate", "check:\n  - run: touch ../checked\n    when: app/**\n")
      open_and_change
      world.write("repo/doc/readme.txt", "outside\n")
      outside = world.gate("check")
      File.delete(world.path("repo/doc/readme.txt"))
      world.write("repo/doc/readme.txt", "readme.txt\n")
      world.plan("app.yml", purpose: "別の目的")
      changed_plan = world.gate("check")
      expect([outside.exit_code, changed_plan.exit_code]).to eq [1, 1]
      expect(outside.output).to include("outside scope: doc/readme.txt")
      expect(changed_plan.output).to include("changed since start")
      expect([File.exist?(world.path("checked")), File.exist?(world.path("ai/first.prompt"))]).to eq [false, false]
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
  def runs(name) = File.exist?(world.path(name)) ? File.readlines(world.path(name)).size : 0
  def exclude_dotgate = File.write(File.join(repo, ".git/info/exclude"), ".gate\n")
  def counting_check(command = "echo x >> ../runs")
    exclude_dotgate
    world.write("repo/.gate", "check:\n  - run: #{command}\n    when: app/**\n")
    open_and_change
  end
  requirement "gate は、HEAD と変更が直前の check と同じなら、通った検査を流し直さず、落ちた検査と新しいコマンドだけを流す" do
    it "一部だけ流す" do
      counting_check
      world.write("repo/app/x.rb", "# note\n")
      expect(world.gate("check").exit_code).to eq 1
      approved = world.gate("check", "--approve-comments")
      expect(approved.exit_code).to eq 0
      expect(approved.stderr).to include("✓ echo x >> ../runs · reused the last pass, not run", "approved: app/x.rb")
      third = world.gate("check")
      expect(third.stderr).to include("✓ comments", "reused the last pass", "review   ✓ pass")
      expect(runs("runs")).to eq 1

      world.write("repo/.gate", "check:\n  - run: echo x >> ../runs\n    when: app/**\n  - run: echo x >> ../added\n    when: app/**\n")
      expect(world.gate("check").exit_code).to eq 0
      expect([runs("runs"), runs("added")]).to eq [1, 1]
      world.write("repo/.gate", "check:\n  - run: echo y >> ../runs\n    when: app/**\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(runs("runs")).to eq 2

      world.write("repo/.gate", "check:\n  - run: echo x >> ../passed\n    when: app/**\n  - run: echo x >> ../failed; false\n    when: app/**\n")
      2.times { expect(world.gate("check").exit_code).to eq 1 }
      expect([runs("passed"), runs("failed")]).to eq [1, 2]
    end
  end
  requirement "gate は、直前の check から HEAD か変更が変わった時か、check の途中でファイルが変わった時に、当たる検査を全部流す" do
    it "全部流す" do
      counting_check
      2.times { world.gate("check") }
      world.write("repo/app/a.txt", "changed again\n")
      world.gate("check")
      expect(runs("runs")).to eq 2

      world.git(repo, "commit", "-q", "--allow-empty", "-m", "moved")
      world.gate("check")
      expect(runs("runs")).to eq 3

      fake = File.read(world.path("bin/fake-claude"))
      world.write("repo/app/a.txt", "during\n")
      world.rewrite_during_claude("app/a.txt", "changed\nlate\n")
      expect(world.gate("check").stderr).to include("files changed during check")
      world.write("bin/fake-claude", fake, executable: true)
      world.write("repo/app/a.txt", "during\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("check").stderr).to include("reused the last pass")
      expect(runs("runs")).to eq 5

      expect(world.gate("abort").exit_code).to eq 0
      FileUtils.rm_f(world.path("runs"))
      world.write("repo/.gate", "check:\n  - run: echo x >> ../runs; test -e ../once || { touch ../once; echo late >> doc/readme.txt; }\n    when: app/**\n")
      world.write("repo/doc/readme.txt", "memo\n")
      open_and_change
      world.gate("check")
      world.write("repo/doc/readme.txt", "memo\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(runs("runs")).to eq 2
    end
  end
  requirement "gate は、同時に記録を書いても行を混ぜず、書けない時は理由を出して続ける" do
    it "行が混ざらない" do
      folder = Dir.mktmpdir
      records = Gate::Records.new(folder)
      pids = 4.times.map do
        fork do
          10.times { records.add(outcome: "abort", commit: nil, plan: "title: 題\n", files: [], attempts: [{ "failed" => false, "screen" => "x" * 2000 }]) }
          exit!(0)
        end
      end
      pids.each { Process.wait(it) }
      lines = File.readlines(File.join(folder, "log.jsonl"), chomp: true)
      expect(lines.size).to eq 40
      expect(lines.map { JSON.parse(it)["attempts"].size }).to all(eq 1)
    end
    it "書けない時は理由を出して続ける" do
      file = world.write("log.jsonl", "")
      records = Gate::Records.new(file)
      expect { records.add(outcome: "ok", commit: "c", plan: "title: 題\n", files: [], attempts: []) }.to output(/could not write the record/).to_stderr
    end
  end
end
