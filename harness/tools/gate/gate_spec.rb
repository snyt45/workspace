require "yaml"
require_relative "../../test/spec_helper"
require_relative "../../test/spec_md/spec_md_world"

# 理由: 例は、本物の git・gate・review・review-plan・gitleaks・受け入れ基準で動かす。偽物は claude だけにして、本物とずれても通る偽物を持たない
class GateWorld < SpecMdWorld
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  CRITERIA = File.join(DOTFILES, "harness/acceptance-criteria.yml")
  # 理由: claude の偽物が役を見分ける印は、review のテストが持つ物を借りる（2か所に写さない）
  ROLE_MARKERS = Module.new.tap { it.module_eval(File.read(File.join(DOTFILES, "harness/tools/review/starting_state.rb")), "review/starting_state.rb") }::StartingState::ROLE_MARKERS
  FILES = %w[app/a.txt app/b.txt app/c.txt doc/readme.txt parts/clock/clock parts/clock/spec.md parts/old/spec.md]
  TITLE = "fix: 入力を検証する"
  PLANS = { "app" => %w[app/**], "parts" => %w[parts/**], "shared" => %w[doc doc/** shared/**], "doc" => %w[doc/**] }
  SECONDS = / +\d+\.\ds\z/
  COMMIT_HASH = /(?<=committed: |merged: |already has |start |now )\h{7}|\A\h{7}(?=  )/
  PLAN_FINDING = { findings: [{ place: "仕様 1", text: "何を見れば満たしたか分からない", required: true, reason: "できたかを決められない", evidence: "計画 仕様 1" }] }.to_json
  SECRET_SAMPLE = "#!/bin/sh\necho 'TOKEN = \"#{FAKE_TOKEN}\"'\n"

  def initialize(files: FILES, table: [], review: nil, plan_review: nil, without_gitleaks: false)
    super()
    @without_gitleaks = without_gitleaks
    repo = git_repository("repo")
    files.each { write("repo/#{it}", content_of(it)) }
    write("repo/.gate", table.join("\n") + "\n") unless table.empty?
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    FileUtils.ln_s(GATE, path("bin/gate"))
    write("bin/secret-sample", SECRET_SAMPLE, executable: true)
    fake_claude("fake-claude", roles: ROLE_MARKERS)
    answer_ai(review, plan_review)
    PLANS.each { |name, scope| write("#{name}.yml", plan_yaml(scope)) }
  end

  def command_folder = path("repo")

  # 理由: 社外秘の語の一覧は空にし（作業者の環境の語で結果が変わらないように）、外の gate check が渡す GATE_FILES と GATE_CHECKS は消す
  def command_env
    { "PATH" => "#{path('bin')}:/usr/bin:/bin#{@without_gitleaks ? '' : ":#{ENV['PATH']}"}", "CONFIDENTIAL_WORDS" => path("no-words"), "REVIEW_AI" => path("bin/fake-claude"), "REVIEW_AI_TIMEOUT_SECONDS" => "60", "GATE_FILES" => nil, "GATE_CHECKS" => nil }
  end

  # 理由: コミットの番号と検査にかかった秒数は毎回変わるので、決まった印に置き換える
  def steady(line) = line.gsub(COMMIT_HASH, "<hash>").gsub(SECONDS, " <s>").gsub(root, "<場所>")

  private

  def answer_ai(review, plan_review)
    found = review ? { findings: [{ file: review[/\A\S+(?=:)/], line: review[/:(\d+)/, 1].to_i, text: review.split(" ", 2).last }] } : { findings: [] }
    write("ai/first.json", found.to_json)
    write("ai/adversarial.json", { findings: [] }.to_json)
    write("ai/confirm.json", { decisions: review ? [{ finding: "F1", scene: "読む", trace: [{ file: "app/a.txt", line: 1, quote: "changed" }], reason: "目的に反する", required: true }] : [] }.to_json)
    write("ai/judge.json", { items: passing_items }.to_json)
    write("ai/plan.json", plan_review == :broken ? "" : plan_review || { findings: [] }.to_json)
    write("ai/plan.fail", "broken") if plan_review == :broken
  end

  # 理由: 本物の受け入れ基準の項目を全部、成功した検査（secrets）を根拠に合格にする。review は項目の欠けを不合格にするため
  def passing_items
    YAML.safe_load_file(CRITERIA).fetch("criteria").flat_map { |c| c.fetch("items").map { { criterion: c["name"], item: it["text"], pass: true, evidence: { check: "tools/gate/secrets" } } } }
  end

  def plan_yaml(scope) = "title: \"#{TITLE}\"\npurpose: 目的\nscope:\n#{scope.map { "  - #{it}" }.join("\n")}\nspec:\n  - 仕様\ndesign:\n  - 設計\n"

  def content_of(file)
    return "# 部品\n\n" + (1..2).map { "## 規則#{it}\n\n```console\n$ run #{it}\n```\n" }.join("\n") if file.end_with?("spec.md")
    "#{File.basename(file)}\n"
  end
end

RSpec.part do
  Example = Data.define(:kind, :text)

  def console(screen, **world_options)
    world = GateWorld.new(**world_options)
    lines = screen.lines(chomp: true)
    expect(world.replay(Example.new("console", lines))).to eq(lines)
    expect(world.failed_with_stdout).to be_empty
  ensure
    world&.cleanup
  end

  requirement "gate は、start で開いて題と範囲を出し、範囲の外の前からの変更は持ち込みにして外す" do
    it "計画を渡して start すると、gate は、まとまりを開いて、題と範囲を表示する" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
      SCREEN
    end
    it "start の時点で範囲の外にコミットしていない変更があると、gate は、持ち込みとして対象から外す" do
      console(<<~'SCREEN')
        $ echo memo > doc/readme.txt
        $ echo memo > memo.txt
        $ git add doc/readme.txt
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        carried in (left alone): doc/readme.txt, memo.txt
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate ok
        committed: <hash> fix: 入力を検証する
        $ git show --name-only --format=
        app/a.txt
        $ git status --short
        M  doc/readme.txt
        ?? memo.txt
      SCREEN
    end
    it "範囲の中にコミットしていない変更が start の前からあると、gate は、まとまりの対象に入れる" do
      console(<<~'SCREEN')
        $ echo early > app/a.txt
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
      SCREEN
    end
  end

  requirement "gate は、計画のキーが足りないか、計画のほかを渡されると、理由を出して開かない" do
    it "計画のキーが足りないか形が違うと、gate は、足りないキーを全部出して、開かない" do
      console(<<~'SCREEN')
        $ printf 'title: 題\npurpose: ""\nscope: app/**\n' > ../plan.yml
        $ gate start ../plan.yml
        gate: plan has missing or malformed keys: purpose, scope, spec, design
        (exit 1)
        $ printf 'title: [' > ../plan.yml
        $ gate start ../plan.yml
        gate: plan has missing or malformed keys: yaml
        (exit 1)
        $ gate start ../none.yml
        gate: no plan file: ../none.yml
        (exit 1)
      SCREEN
    end
    it "計画のファイルのほかを渡すと、gate は、使い方を出して、開かない" do
      console(<<~'SCREEN')
        $ gate start
        gate: usage: gate start <plan.yml>
        (exit 1)
        $ gate start ../app.yml --msg x
        gate: usage: gate start <plan.yml>
        (exit 1)
        $ gate start step 'app/**'
        gate: usage: gate start <plan.yml>
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、開いている間は2つ目の start を断り、開いていない間は check と ok を断る" do
    it "まとまりを開いている間、gate は、もう1つの start を断る" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ gate start ../doc.yml
        gate: already open: fix: 入力を検証する (gate ok or gate abort first)
        (exit 1)
      SCREEN
    end
    it "まとまりを開いていないとき、gate は、check・ok を断る" do
      console(<<~'SCREEN')
        $ gate check
        gate: gate is not open (gate start)
        (exit 1)
        $ gate ok
        gate: gate is not open (gate start)
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、start で review-plan に計画を読ませ、必須の指摘か実行の失敗を見つけたら開かない" do
    it "計画を渡して start すると、gate は、計画を review-plan に読ませ、必須の指摘を見つけたら開かない" do
      console(<<~'SCREEN', files: %w[app/a.txt], plan_review: GateWorld::PLAN_FINDING)
        $ gate start ../app.yml
        required finding: F1 (仕様 1) 何を見れば満たしたか分からない (できたかを決められない)
        gate: plan review found a required issue; not opened
        (exit 1)
        $ test -e .git/gate.json || echo 開いていない
        開いていない
      SCREEN
    end
    it "計画のレビューを実行できないと、gate は、理由を出して開かない" do
      console(<<~'SCREEN', files: %w[app/a.txt], plan_review: :broken)
        $ gate start ../app.yml
        gate: plan review could not run: AI call failed (<場所>/bin/fake-claude): broken
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、start で review-plan の任意の指摘を1件1行で出して開く" do
    it "任意の指摘があると、gate は、1件1行で出し、必須の指摘が無ければ開く" do
      plan_review = { findings: [
        { place: "仕様 2", text: "境界の値が決まっていない", required: false, reason: "細部", evidence: "計画 仕様 2" },
        { place: "仕様 3", text: "無い時の扱いが決まっていない", required: false, reason: "細部", evidence: "計画 仕様 3" },
      ] }.to_json
      console(<<~'SCREEN', files: %w[app/a.txt], plan_review:)
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        optional finding F1 (仕様 2) 境界の値が決まっていない (細部)
        optional finding F2 (仕様 3) 無い時の扱いが決まっていない (細部)
      SCREEN
    end
  end

  requirement "gate は、計画の scope か design が変わると、plan の段で知らせ、前の check を無効にする" do
    it "計画の scope か design を書き換えると、gate は、check の plan の段で知らせ、新しい scope を範囲にする" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > doc/readme.txt
        $ gate check
        plan     fix: 入力を検証する
        files    ✗ outside scope: doc/readme.txt
                   ask the lead to add it to scope in the plan if it belongs to this work

        ✗ FAILED · not counted <s>
        (exit 1)
        $ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\n  - doc/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n' > ../app.yml
        $ gate check
        plan     fix: 入力を検証する
                 · scope changed
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate check
        plan     fix: 入力を検証する
                 · scope changed
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
      SCREEN
    end
    it "計画のファイルが start の後に変わったとき、gate は、check の plan の段で知らせ、前の check を無効にする" do
      console(<<~'SCREEN')
        $ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
        $ gate start ../plan.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../plan.yml
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丁\n' > ../plan.yml
        $ gate ok
        gate: diff changed since check (run gate check again)
        (exit 1)
        $ gate check
        plan     fix: 入力を検証する
                 · design changed
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
      SCREEN
    end
  end

  requirement "gate は、不合格が3回になると check を断り、同じ計画の間は断り続け、変わると数え直す" do
    it "不合格が3回になると、gate は、check を断り、開き直しても同じ計画の間は断り続け、title・purpose・spec を変えると数え直す" do
      console(<<~'SCREEN', files: %w[app/a.txt], review: "app/a.txt:1 読めない")
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ gate check > /dev/null 2>&1 || true
        $ gate check > /dev/null 2>&1 || true
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✗ required finding: F1 (app/a.txt:1) 読めない (目的に反する)

        ✗ FAILED · attempt 3 of 3 <s>
        (exit 1)
        $ gate check
        gate: 3 failures. ask the lead to change title, purpose or spec in the plan, then gate abort and gate start again
        (exit 1)
        $ gate abort
        closed
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ gate check
        gate: 3 failures. ask the lead to change title, purpose or spec in the plan, then gate abort and gate start again
        (exit 1)
        $ gate abort
        closed
        $ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 別の仕様\ndesign:\n  - 設計\n' > ../app.yml
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ gate check > /dev/null 2>&1 || true
        $ gate check > /dev/null 2>&1 || true
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✗ required finding: F1 (app/a.txt:1) 読めない (目的に反する)

        ✗ FAILED · attempt 3 of 3 <s>
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、files の段で持ち込みの変更か start の後のコミットを見つけると、check も ok も止める" do
    it "持ち込みのファイルを触ったとき、gate は、check も ok も止める" do
      console(<<~'SCREEN')
        $ echo memo > doc/readme.txt
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        carried in (left alone): doc/readme.txt
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ echo more >> doc/readme.txt
        $ gate ok
        gate: touched carried-in files: doc/readme.txt
        (exit 1)
        $ gate check
        plan     fix: 入力を検証する
        files    ✗ touched carried-in files: doc/readme.txt

        ✗ FAILED · not counted <s>
        (exit 1)
      SCREEN
    end
    it "start の後にコミットが増えたとき、gate は、check を通さず、ok でもコミットしない" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ echo other > doc/readme.txt
        $ git commit -q -m 割り込み doc/readme.txt
        $ gate ok
        gate: HEAD moved since start
        (exit 1)
        $ gate check
        plan     fix: 入力を検証する
        files    ✗ HEAD moved (start <hash>, now <hash>)

        ✗ FAILED · not counted <s>
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、.gate の行の glob に当たる変更だけについて、行の検査を走らせる" do
    it "変わったファイルが .gate の行の glob に当たるとき、gate は、check で、行の検査を走らせる" do
      console(<<~'SCREEN', files: %w[app/a.txt], table: ["app/** echo app", "bad/** false"])
        $ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\n  - bad/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n' > ../plan.yml
        $ gate start ../plan.yml
        opened: fix: 入力を検証する (scope: app/**, bad/**)
        plan: ../plan.yml
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
                 ✓ echo app <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ mkdir bad
        $ echo new > bad/x.txt
        $ gate check
        plan     fix: 入力を検証する
        files    2 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
                 ✓ echo app <s>
                 ✗ false <s>

        ✗ FAILED · not counted <s>
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、検査のコマンドに、対象のファイルを GATE_FILES に1行に1つで渡す" do
    it "検査のコマンドには、gate は、対象のファイルを GATE_FILES に1行に1つで渡す" do
      console(<<~'SCREEN', files: %w[app/a.txt doc/readme.txt], table: [%q(** test "$GATE_FILES" = app/a.txt)])
        $ echo memo > doc/readme.txt
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        carried in (left alone): doc/readme.txt
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
                 ✓ test "$GATE_FILES" = app/a.txt <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
      SCREEN
    end
  end

  requirement "gate は、検査が失敗すると、出力を画面と記録に入れ、gate log で回ごとに出し直す" do
    it "検査のコマンドが失敗すると、gate は、出力を画面と記録に入れ、gate log が、失敗した check の分も出し直す" do
      console(<<~'SCREEN', files: %w[app/a.txt], table: ["app/** test -f app/fixed || { echo 失敗の中身; exit 1; }"])
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ gate check > /dev/null 2>&1 || true
        $ touch app/fixed
        $ gate check
        plan     fix: 入力を検証する
        files    2 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
                 ✓ test -f app/fixed || { echo 失敗の中身; exit 1; } <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate ok
        committed: <hash> fix: 入力を検証する
        $ gate log $(git rev-parse --short HEAD)
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
                 ✗ test -f app/fixed || { echo 失敗の中身; exit 1; } <s>
                     失敗の中身

        ✗ FAILED · not counted <s>
        plan     fix: 入力を検証する
        files    2 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
                 ✓ test -f app/fixed || { echo 失敗の中身; exit 1; } <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate log 0000000
        gate: no record: 0000000
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、check のあとに .gate が変わると、ok でコミットしない" do
    it "check のあとに .gate が変わったとき、gate は、ok でコミットしない" do
      console(<<~'SCREEN')
        $ echo changed > app/a.txt
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ echo '# 足した' >> .gate
        $ gate ok
        gate: diff changed since check (run gate check again)
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、範囲のファイルに秘密情報があるか調べられないと、check を通さず、値は出さずに知らせる" do
    it "範囲のファイルに秘密情報があるとき、gate は、check を通さず、値は出さずに場所を知らせる" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ secret-sample > app/a.txt
        $ secret-sample > app/new.txt
        $ gate check
        plan     fix: 入力を検証する
        files    2 in scope
        checks   ✗ tools/gate/secrets <s>
                     app/a.txt:1（github-pat）
                     app/new.txt:1（github-pat）
                 ✓ tools/review/check-comments <s>

        ✗ FAILED · not counted <s>
        (exit 1)
      SCREEN
    end
    it "秘密情報を調べられないとき、gate は、check を通さず、調べられなかったと知らせる" do
      console(<<~'SCREEN', files: %w[app/a.txt], without_gitleaks: true)
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✗ tools/gate/secrets <s>
                     gitleaks is not installed, so secrets were not checked (mise use -g gitleaks)
                 ✓ tools/review/check-comments <s>

        ✗ FAILED · not counted <s>
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、範囲のファイルにコメントを足すと、check を通さず、足した場所を知らせる" do
    it "範囲のファイルにコメントを足したとき、gate は、check を通さず、足したコメントの場所を知らせる" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ printf '# 足した\nx = 1\n' > app/new.rb
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✗ tools/review/check-comments <s>
                     app/new.rb:1（# 足した）

        ✗ FAILED · not counted <s>
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、仕様を直すと、check で消えた行と足された行を出し、直さなければ出さない" do
    it "仕様を直したとき、gate は、check で、消えた行と足された行を、差分の最初に出し、直していなければ出さない" do
      console(<<~'SCREEN')
        $ gate start ../parts.yml
        opened: fix: 入力を検証する (scope: parts/**)
        plan: ../parts.yml
        $ echo '## 規則3' >> parts/clock/spec.md
        $ printf '# 部品\n\n## 規則1\n\n```console\n$ run 1\n```\n' > parts/old/spec.md
        $ gate check
        plan     fix: 入力を検証する
        files    2 in scope
                 spec changed: parts/clock/spec.md
                 +## 規則3
                 spec changed: parts/old/spec.md
                 -## 規則2
                 -```console
                 -$ run 2
                 -```
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ git checkout -q parts
        $ echo changed > parts/clock/clock
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
      SCREEN
    end
    it "仕様の変更を出す検査が失敗したとき、gate は、files の段を通さず、失敗を知らせる" do
      console(<<~'SCREEN')
        $ gate start ../parts.yml
        opened: fix: 入力を検証する (scope: parts/**)
        plan: ../parts.yml
        $ echo '## 規則3' >> parts/clock/spec.md
        $ GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=diff.external GIT_CONFIG_VALUE_0=false gate check
        plan     fix: 入力を検証する
        files    ✗ spec_changes failed: spec_changes: git diff failed: fatal: external diff died, stopping at parts/clock/spec.md

        ✗ FAILED · not counted <s>
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、検査が全部通ると、計画と成功した検査と差分を review に渡して呼ぶ" do
    it "検査が全部通ったとき、gate は、review のコマンドを計画と基準と起点を付けて呼ぶ" do
      console(<<~'SCREEN', files: %w[app/a.txt], table: ["app/** echo app"])
        $ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
        $ gate start ../plan.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../plan.yml
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
                 ✓ echo app <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ grep '^- tools\|^- echo' ../ai/judge.prompt
        - tools/gate/secrets
        - tools/review/check-comments
        - echo app
        $ grep '^purpose: ' ../ai/first.prompt
        purpose: 甲
        $ grep '^+++ \|^+changed' ../ai/first.prompt
        +++ b/app/a.txt
        +changed
        $ grep -o '"criterion":"価値がある"' ../ai/judge.prompt | head -1
        "criterion":"価値がある"
        $ gate ok
        committed: <hash> fix: 入力を検証する
      SCREEN
    end
  end

  requirement "gate は、下のフォルダや worktree の下から打っても、先頭で打った時と同じに動く" do
    it "下のフォルダで check を打っても、gate は、先頭で打った時と同じに、.gate の検査を走らせて止める" do
      console(<<~'SCREEN', files: %w[app/a.txt], table: ["app/** false"])
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ cd app && gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
                 ✗ false <s>

        ✗ FAILED · not counted <s>
        (exit 1)
      SCREEN
    end
    it "下のフォルダで check が通ったあと、gate は、先頭で ok を打っても、先頭で check が通ったあと下で ok を打っても、コミットする" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ cd app && gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate ok
        committed: <hash> fix: 入力を検証する
        $ printf 'title: "fix: 続き"\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n' > ../next.yml
        $ gate start ../next.yml
        opened: fix: 続き (scope: app/**)
        plan: ../next.yml
        $ echo again > app/a.txt
        $ gate check
        plan     fix: 続き
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ cd app && gate ok
        committed: <hash> fix: 続き
      SCREEN
    end
    it "worktree の下のフォルダで打っても、gate は、worktree の先頭で打った時と同じに動く" do
      console(<<~'SCREEN')
        $ git worktree add -q ../side -b side
        $ cd ../side/app && gate start ../../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../../app.yml
        $ echo changed > ../side/app/a.txt
        $ cd ../side/app && gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ cd ../side/app && gate ok
        committed: <hash> fix: 入力を検証する
      SCREEN
    end
  end

  requirement "gate は、ok でコミットすると、記録を足し、gate log は、新しい順に、題と check の回を出す" do
    it "ok でコミットすると、gate は、記録を足し、gate log は、コミットの名前・題・check の回を新しい順に出す" do
      console(<<~'SCREEN')
        $ gate log
        no records
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate ok
        committed: <hash> fix: 入力を検証する
        $ gate log
        <hash>  fix: 入力を検証する  ✓ PASSED · attempt 1
        $ test -f .git/gate/log.jsonl && echo ある
        ある
      SCREEN
    end
  end

  requirement "gate は、check で見せた差分のままの時だけ、ok でコミットする" do
    it "check で見せた差分のままのとき、gate は、ok で範囲のファイルを start のメッセージでコミットする" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate ok
        committed: <hash> fix: 入力を検証する
        $ git status --short
      SCREEN
    end
    it "check のあとに差分が変わったとき、gate は、ok でコミットしない" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ echo changed again > app/a.txt
        $ gate ok
        gate: diff changed since check (run gate check again)
        (exit 1)
        $ git log --format=%s
        first
      SCREEN
    end
    it "check をしていないとき、gate は、ok でコミットしない" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ gate ok
        gate: check has not passed (run gate check)
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、ファイルの削除・移動・リンクの置き換えがあっても、見せた差分のままコミットする" do
    it "範囲の中のファイルを削除や移動したとき、gate は、見せた差分のままコミットする" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ rm app/a.txt
        $ git rm -q app/b.txt
        $ git mv app/c.txt app/d.txt
        $ gate check
        plan     fix: 入力を検証する
        files    4 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate ok
        committed: <hash> fix: 入力を検証する
        $ git show --name-status --format=
        D	app/a.txt
        D	app/b.txt
        R100	app/c.txt	app/d.txt
        $ git status --short
      SCREEN
    end
    it "範囲の中のフォルダを移して元の場所にリンクを置いたとき、gate は、見せた差分のままコミットする" do
      console(<<~'SCREEN')
        $ gate start ../shared.yml
        opened: fix: 入力を検証する (scope: doc, doc/**, shared/**)
        plan: ../shared.yml
        $ mkdir shared
        $ git mv doc shared/doc
        $ ln -s shared/doc doc
        $ gate check
        plan     fix: 入力を検証する
        files    3 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate ok
        committed: <hash> fix: 入力を検証する
        $ git show --name-status --format=
        A	doc
        R100	doc/readme.txt	shared/doc/readme.txt
        $ git status --short
      SCREEN
    end
    it "範囲の中のフォルダを git mv でなく mv で移して元の場所にリンクを置いたとき、gate は、見せた差分のままコミットする" do
      console(<<~'SCREEN')
        $ gate start ../shared.yml
        opened: fix: 入力を検証する (scope: doc, doc/**, shared/**)
        plan: ../shared.yml
        $ mkdir shared
        $ mv doc shared/doc
        $ ln -s shared/doc doc
        $ gate check
        plan     fix: 入力を検証する
        files    3 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate ok
        committed: <hash> fix: 入力を検証する
        $ git show --name-status --format=
        A	doc
        R100	doc/readme.txt	shared/doc/readme.txt
        $ git status --short
      SCREEN
    end
    it "範囲の中のリンクをフォルダに置き換えたとき、gate は、見せた差分のままコミットする" do
      console(<<~'SCREEN')
        $ ln -s doc app/link
        $ git add app/link
        $ git commit -q -m link
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ rm app/link
        $ mkdir app/link
        $ echo new > app/link/new.txt
        $ gate check
        plan     fix: 入力を検証する
        files    2 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate ok
        committed: <hash> fix: 入力を検証する
        $ git show --name-status --format=
        D	app/link
        A	app/link/new.txt
        $ git status --short
      SCREEN
    end
    it "check のあとにリンクの指す先が変わったとき、gate は、ok でコミットしない" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ ln -s ../doc app/link
        $ gate check
        plan     fix: 入力を検証する
        files    2 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ ln -sfn ../parts app/link
        $ gate ok
        gate: diff changed since check (run gate check again)
        (exit 1)
      SCREEN
    end
  end

  requirement "gate は、abort すると、レビューまで進んでいれば記録に残し、作業フォルダの変更は残す" do
    it "レビューまで進んだ作業を abort すると、gate は、記録に残し、レビューまで進んでいない作業を abort しても、記録に残さない" do
      console(<<~'SCREEN', files: %w[app/a.txt])
        $ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
        $ gate start ../plan.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../plan.yml
        $ echo changed > app/a.txt
        $ gate check
        plan     fix: 入力を検証する
        files    1 in scope
        checks   ✓ tools/gate/secrets <s>
                 ✓ tools/review/check-comments <s>
        review   ✓ pass

        ✓ PASSED · gate ok to commit <s>
        $ gate abort
        closed
        $ gate start ../plan.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../plan.yml
        $ gate abort
        closed
        $ gate log
        -------  fix: 入力を検証する  ✗ ABORTED · attempt 1
      SCREEN
    end
    it "abort すると、gate は、記録を捨て、作業フォルダの変更を残す" do
      console(<<~'SCREEN')
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
        $ echo changed > app/a.txt
        $ gate abort
        closed
        $ git status --short
         M app/a.txt
        $ gate start ../app.yml
        opened: fix: 入力を検証する (scope: app/**)
        plan: ../app.yml
      SCREEN
    end
  end

  requirement "gate は、merge で、枝を gate ok から wt rm まで順に通し、途中の失敗では main も worktree も残して止まる" do
    prepare = <<~'SCREEN'
      $ mkdir -p harness/test scripts
      $ printf '#!/bin/sh\necho harness >> ../ran\ntest ! -e ../fail || { echo "1 spec failed"; echo "failed parts: gate"; exit 1; }\n' > harness/test/run
      $ printf '#!/bin/sh\necho scripts >> ../ran\ngit commit -q --allow-empty -m untested\n' > scripts/run_tests.rb
      $ printf '#!/bin/sh\necho "$*" >> ../wt.ran\ntest ! -e ../fail-wt || { echo "wt: there are uncommitted changes"; exit 1; }\n' > ../bin/wt
      $ chmod +x harness/test/run scripts/run_tests.rb ../bin/wt
    SCREEN
    open_side = <<~'SCREEN'
      $ git add harness scripts && git commit -q -m tests
      $ git worktree add -q ../side -b side
      $ cd ../side && gate start ../app.yml
      opened: fix: 入力を検証する (scope: app/**)
      plan: ../app.yml
      $ echo changed > ../side/app/a.txt
    SCREEN
    check_side = "$ cd ../side && gate check > /dev/null 2>&1\n"

    it "全部通ると、gate は、コミットしてテストを流し、main に取り込んで worktree を消し、取り込んだコミットを出す" do
      console(prepare + open_side + check_side + <<~'SCREEN', files: %w[app/a.txt])
        $ git commit -q --allow-empty -m moved && git worktree add -q --detach ../other
        $ gate merge side
        merged: <hash> fix: 入力を検証する
        $ cat ../ran ../wt.ran
        harness
        scripts
        rm side
        $ git log --format=%s
        fix: 入力を検証する
        moved
        tests
        first
      SCREEN
    end
    it "途中で失敗すると、gate は、段と理由を1行で出して止まり、取り込みの前なら main も worktree も残し、後なら取り込み済みと出す" do
      console(prepare + open_side + <<~'NOT_CHECKED' + check_side + <<~'SCREEN', files: %w[app/a.txt])
        $ gate merge side
        gate: merge stopped at gate ok, output: <場所>/repo/.git/gate/merge.log
        (exit 1)
      NOT_CHECKED
        $ cd ../side && gate merge side
        gate: merge stopped at start, output: <場所>/repo/.git/worktrees/side/gate/merge.log
        (exit 1)
        $ touch ../fail && gate merge side
        gate: merge stopped at harness/test/run, output: <場所>/repo/.git/gate/merge.log (gate ok done)
        (exit 1)
        $ cat .git/gate/merge.log
        1 spec failed
        failed parts: gate
        $ gate merge side
        gate: merge stopped at gate ok, output: <場所>/repo/.git/gate/merge.log
        (exit 1)
        $ git log --format=%s
        tests
        first
        $ test -d ../side && test ! -e ../wt.ran && echo 残っている
        残っている
        $ rm ../fail && echo memo > ../side/memo.txt
        $ cd ../side && gate start ../app.yml > /dev/null && echo again > app/a.txt && gate check > /dev/null 2>&1
        $ gate merge side
        gate: merge stopped at clean worktree, output: <場所>/repo/.git/gate/merge.log (gate ok done)
        (exit 1)
        $ cat .git/gate/merge.log
        uncommitted changes: memo.txt
        $ rm ../side/memo.txt && touch ../fail-wt
        $ cd ../side && gate start ../app.yml > /dev/null && echo third > app/a.txt && gate check > /dev/null 2>&1
        $ gate merge side
        gate: merge stopped at wt rm, output: <場所>/repo/.git/gate/merge.log (main already has <hash> fix: 入力を検証する, worktree remains)
        (exit 1)
      SCREEN
    end
  end
end
