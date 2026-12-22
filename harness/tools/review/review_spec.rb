require "json"
require "rbconfig"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "../lib/ai_answers"

RSpec.part do
  ROOT = File.join(Sandbox::DOTFILES, "harness/tools/review")
  REVIEW = File.join(ROOT, "review")
  REVIEW_PLAN = File.join(ROOT, "review-plan")
  CHECK_COMMENTS = File.join(ROOT, "check-comments")
  MEASURE = File.join(ROOT, "samples/measure")
  PROMPTS = File.join(ROOT, "prompts")
  ROLE_MARKERS = %w[first adversarial confirm].to_h { |role| [File.readlines(File.join(PROMPTS, "#{role}.md"), chomp: true).first, role] }
  PLAN = "title: 題\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 空が弾かれる\ndesign:\n  - 既存に足す\n"
  CRITERIA = <<~YAML
    criteria:
    - name: 価値がある
      items:
      - role: 初見レビュー
        text: 目的を満たしている
      - role: 検査
        text: 検査で見る項目
    - name: 変更しやすい
      items:
      - role: 敵対的レビュー
        text: 責務が分かれている
    - name: 信用できる
      items:
      - role: 今ある reply の hook
        text: hook で見る項目
  YAML

  let(:world) { Sandbox.new }
  let(:repo) { world.git_repository("repo") }
  after { world.cleanup }

  before do
    world.write("plan.yml", PLAN)
    world.write("criteria.yml", CRITERIA)
    world.write("repo/app/a.rb", "x = 1\n")
    world.git(repo, "add", "app/a.rb")
    world.git(repo, "commit", "-q", "-m", "first")
    world.fake_claude("fake-claude", roles: ROLE_MARKERS)
    answer("first", findings: [])
    answer("adversarial", findings: [])
    answer("confirm", decisions: [])
  end

  def answer(role, data) = world.write("ai/#{role}.json", JSON.generate(data))

  def run_review(*args, env: {}, plan: world.path("plan.yml"))
    world.run([REVIEW, "--plan", plan, "--criteria", world.path("criteria.yml"), *args],
              env: { "REVIEW_AI" => world.path("bin/fake-claude"), "REVIEW_AI_TIMEOUT_SECONDS" => "30", "GATE_FILES" => nil }.merge(env),
              chdir: repo)
  end

  def saved = JSON.parse(world.read("result.json"))
  def prompt(role) = world.read("ai/#{role}.prompt")

  def scripted_ai(answers)
    roles = ROLE_MARKERS.map { |marker, role| { "marker" => marker, "role" => role } }
    world.write("ai-config.json", JSON.generate({ "roles" => roles, "answers" => answers }))
    script = <<~RUBY
      #!#{RbConfig.ruby}
      require "json"
      prompt = STDIN.read
      root = #{world.root.inspect}
      config = JSON.parse(File.read(File.join(root, "ai-config.json")))
      found = config["roles"].find { |it| prompt.include?(it["marker"]) }
      exit 3 unless found
      ids = prompt.scan(/"id":"(F\\d+)"/).flatten
      File.open(File.join(root, "ai", "calls.jsonl"), "a") do |file|
        file.flock(File::LOCK_EX)
        file.puts(JSON.generate({ "role" => found["role"], "ids" => ids }))
      end
      puts JSON.generate(config["answers"].fetch(found["role"]))
    RUBY
    world.write("bin/scripted-ai", script, executable: true)
    world.path("bin/scripted-ai")
  end

  def call_log = world.read("ai/calls.jsonl").lines.map { JSON.parse(it) }

  requirement "review は、check-comments で、HEAD と違うファイルに足されたコメントだけをファイルと行で出し、無ければ何も出さない" do
    it "新しいファイルと既存ファイルの足した行を出し、字下げだけの変更とコメントの移し替えは出さない" do
      world.write("repo/app/b.rb", "# 前から\nx = 1\n")
      world.write("repo/app/old.rb", "# 前から\nx = 1\n")
      world.git(repo, "add", "app/b.rb", "app/old.rb")
      world.git(repo, "commit", "-q", "-m", "more")
      world.write("repo/app/new.rb", "x = 1\n# 説明\n")
      world.git(repo, "add", "-N", "app/new.rb")
      world.write("repo/app/b.rb", "# 前から\nx = 1\n  # 足した\n")

      found = world.run([CHECK_COMMENTS], env: { "GATE_FILES" => nil }, chdir: repo)

      expect(found.exit_code).to eq 1
      expect(found.stderr).to include("app/new.rb:2（# 説明）", "app/b.rb:3（# 足した）")
      expect(found.stderr).not_to include("# 前から")

      world.git(repo, "add", "-A")
      world.git(repo, "commit", "-q", "-m", "clean")
      world.write("repo/app/c.rb", "# 前から\nx = 1\n")
      world.git(repo, "add", "app/c.rb")
      world.git(repo, "commit", "-q", "-m", "c")
      world.write("repo/app/c.rb", "if y\n  # 前から\n  x = 1\nend\n")
      world.git(repo, "mv", "app/old.rb", "app/renamed.rb")
      none = world.run([CHECK_COMMENTS], env: { "GATE_FILES" => nil }, chdir: repo)

      expect([none.exit_code, none.stderr]).to eq([0, ""])
    end
  end

  requirement "review は、check-comments で、理由・例のラベルと shebang と道具への指示のコメントを出さない" do
    it "ラベルの付いたコメントと shebang と道具への指示だけを足すと何も出さない" do
      world.write("repo/app/tool.sh", "x=1\n")
      world.git(repo, "add", "app/tool.sh")
      world.git(repo, "commit", "-q", "-m", "tool")
      world.write("repo/app/tool.sh", "#!/bin/sh\n# 理由: Safari は 100vh にツールバーを含める\n# 例: ~/work/toypo-api\n# shellcheck disable=SC2086\nx=1\n")

      run = world.run([CHECK_COMMENTS], env: { "GATE_FILES" => nil }, chdir: repo)

      expect([run.exit_code, run.stderr]).to eq([0, ""])
    end
  end

  requirement "review は、check-comments で、GATE_FILES が並べたファイルだけを調べる" do
    it "並べたファイルの足したコメントだけを出し、空なら何も出さない" do
      world.write("repo/app/b.rb", "x = 1\n")
      world.git(repo, "add", "app/b.rb")
      world.git(repo, "commit", "-q", "-m", "b")
      world.write("repo/app/carried.rb", "# 持ち込み\n")
      world.write("repo/app/b.rb", "x = 1\n# 足した\n")

      only_b = world.run([CHECK_COMMENTS], env: { "GATE_FILES" => "app/b.rb" }, chdir: repo)
      only_carried = world.run([CHECK_COMMENTS], env: { "GATE_FILES" => "app/carried.rb" }, chdir: repo)
      empty = world.run([CHECK_COMMENTS], env: { "GATE_FILES" => "" }, chdir: repo)

      expect(only_b.stderr).to include("app/b.rb:2（# 足した）")
      expect(only_b.stderr).not_to include("carried")
      expect(only_carried.stderr).to include("app/carried.rb:1（# 持ち込み）")
      expect([empty.exit_code, empty.stderr]).to eq([0, ""])
    end
  end

  requirement "review は、差分を2つのレビューと確かめに渡し、指摘に id を振って結果を JSON に保存する" do
    it "初見と敵対的と確かめだけを呼び、id と出所と確かめの答えを並べて保存する" do
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "意図が読めない" }])
      answer("adversarial", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      answer("confirm", decisions: [
        { finding: "F1", scene: "2 が入る", trace: [{ file: "app/a.rb", line: 1, quote: "x = 2" }], reason: "目的に反する", required: true },
        { finding: "F2", scene: "", trace: [], reason: "起きない", required: false }
      ])
      world.write("repo/app/a.rb", "x = 2\n")

      run = run_review("--save-result", world.path("result.json"))

      expect(run.exit_code).to eq 1
      expect(run.stdout).to include("F1", "意図が読めない", "目的に反する")
      expect(run.stdout).not_to include("空が通る")
      expect(saved["findings"]).to eq([
        { "id" => "F1", "by" => "first", "file" => "app/a.rb", "line" => 1, "text" => "意図が読めない" },
        { "id" => "F2", "by" => "adversarial", "file" => "app/a.rb", "line" => 1, "text" => "空が通る" }
      ])
      expect(saved["decisions"].map { it.slice("finding", "required", "scene", "reason") }).to eq([
        { "finding" => "F1", "required" => true, "scene" => "2 が入る", "reason" => "目的に反する" },
        { "finding" => "F2", "required" => false, "scene" => "", "reason" => "起きない" }
      ])
      expect(saved["decisions"][0]["trace"]).to eq([{ "file" => "app/a.rb", "line" => 1, "quote" => "x = 2" }])
      expect(Dir[world.path("ai/*.prompt")].map { File.basename(it, ".prompt") }.sort).to eq(%w[adversarial confirm first])
    end
  end

  requirement "review は、必須の指摘が無く全ての指摘に真偽の答えがあるなら合格にし、答えが無いか真偽でない指摘は不合格にする" do
    it "任意の指摘だけなら合格にし、答えの無い指摘と真偽でない答えは指摘を示して不合格にする" do
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      world.write("repo/app/a.rb", "x = 2\n")

      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "起きない", required: false }])
      ok = run_review
      expect([ok.exit_code, ok.stdout]).to eq([0, "pass\n"])

      answer("confirm", decisions: [])
      missing = run_review
      expect(missing.exit_code).to eq 1
      expect(missing.stdout).to include("F1")

      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "起きない", required: "no" }])
      wrong = run_review
      expect(wrong.exit_code).to eq 1
      expect(wrong.stdout).to include("F1")
    end
  end

  requirement "review は、必須の指摘に引用が無いか見つからないと任意にし、理由に残す" do
    it "引用の無い指摘と見つからない指摘を任意にし、UTF-8 でないファイルでも落ちずに探す" do
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "一" }, { file: "app/a.rb", line: 1, text: "二" }])
      answer("confirm", decisions: [
        { finding: "F1", scene: "", trace: [], reason: "甲", required: true },
        { finding: "F2", scene: "", trace: [{ file: "app/a.rb", line: 1, quote: "y = 3" }], reason: "乙", required: true }
      ])
      world.write("repo/app/a.rb", "x = 2\n")

      run = run_review("--save-result", world.path("result.json"))

      expect(run.exit_code).to eq 0
      expect(saved["decisions"].map { it["required"] }).to eq([false, false])
      expect(saved["decisions"][0]["reason"]).to include("甲")
      expect(saved["decisions"][1]["reason"]).to include("乙")

      world.write("repo/app/b.dat", "\xff\xfe\n".b)
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "三" }])
      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [{ file: "app/b.dat", line: 1, quote: "y" }], reason: "丙", required: true }])
      binary = run_review("--save-result", world.path("result.json"))

      expect(binary.exit_code).to eq 0
      expect(saved["decisions"][0]["required"]).to be false
      expect(saved["decisions"][0]["reason"]).to include("丙")
    end
  end

  requirement "review は、指摘を4件ごとに確かめに渡し、答えに無い指摘を1回だけ聞き直して他の部分の答えを捨てる" do
    it "4件と1件に分け、答えの無い3件だけを聞き直し、ほかの部分の答えを残さない" do
      findings = %w[一 二 三 四 五].map { { file: "app/a.rb", line: 1, text: it } }
      ai = scripted_ai(
        "first" => { findings: findings },
        "adversarial" => { findings: [] },
        "confirm" => { decisions: %w[F2 F5].map { { "finding" => it, "scene" => "", "trace" => [], "reason" => "r", "required" => false } } }
      )
      world.write("repo/app/a.rb", "x = 2\n")

      run = run_review("--save-result", world.path("result.json"), env: { "REVIEW_AI" => ai })

      confirm_calls = call_log.select { it["role"] == "confirm" }.map { it["ids"] }.sort
      expect(confirm_calls).to eq([%w[F1 F2 F3 F4], %w[F1 F3 F4], %w[F5]])
      expect(saved["decisions"].map { it["finding"] }).to eq(%w[F2 F5])
      expect(run.exit_code).to eq 1
      expect(run.stdout).to include("F1", "F3", "F4")
    end
  end

  requirement "review は、差分が大きいとファイル単位で分けて読み、収まる小さいファイルは前の部分に足す" do
    it "20,000 バイトを超える2つのファイルで2回読み、小さいファイルを足しても回が増えない" do
      answer("first", findings: [{ file: "app/big1.rb", line: 1, text: "空が通る" }])
      answer("confirm", decisions: %w[F1 F2].map { { finding: it, scene: "", trace: [], reason: "r", required: false } })
      world.write("repo/app/big1.rb", "x" * 15_000)
      world.write("repo/app/big2.rb", "y" * 15_000)
      world.write("repo/app/small.rb", "z = 1\n")

      run = run_review("--save-result", world.path("result.json"))

      expect(run.exit_code).to eq 0
      expect(saved["findings"].map { it.slice("id", "by") }).to eq([
        { "id" => "F1", "by" => "first" }, { "id" => "F2", "by" => "first" }
      ])
      expect(saved["findings"].map { it["text"] }.uniq).to eq(["空が通る"])
    end
  end

  requirement "review は、確認項目を役ごとに分け、役ごとの答えの形を指示文に JSON Schema で付ける" do
    it "担当の項目だけを見つける役に、AI が見る項目だけを確かめに渡し、答えの形を付ける" do
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "r", required: false }])
      world.write("repo/app/a.rb", "x = 2\n")

      run_review

      expect(prompt("first")).to include("目的を満たしている", JSON.generate(AiAnswers::BY_ROLE[:first]))
      expect(prompt("first")).not_to include("責務が分かれている", "検査で見る項目", "hook で見る項目")
      expect(prompt("adversarial")).to include("責務が分かれている", JSON.generate(AiAnswers::BY_ROLE[:adversarial]))
      expect(prompt("adversarial")).not_to include("目的を満たしている")
      expect(prompt("confirm")).to include("目的を満たしている", "責務が分かれている", JSON.generate(AiAnswers::BY_ROLE[:confirm]))
      expect(prompt("confirm")).not_to include("検査で見る項目", "hook で見る項目")
    end
  end

  requirement "review は、AI の呼び出しが失敗するか時間切れか答えが JSON でないと、理由を標準エラーに出して終了コード2で終わる" do
    it "失敗と時間切れと JSON でない答えで、標準出力に何も書かずに終わる" do
      world.write("repo/app/a.rb", "x = 2\n")
      world.write("ai/first.fail", "boom")

      failed = run_review

      expect([failed.exit_code, failed.stdout, failed.stderr.include?("boom")]).to eq([2, "", true])

      File.delete(world.path("ai/first.fail"))
      world.write("ai/first.slow", "")
      slow = run_review(env: { "REVIEW_AI_TIMEOUT_SECONDS" => "1" })
      expect([slow.exit_code, slow.stdout, slow.stderr.empty?]).to eq([2, "", false])

      File.delete(world.path("ai/first.slow"))
      world.write("ai/first.json", "まとめます。\n{\"findings\":[]}")
      broken = run_review
      expect([broken.exit_code, broken.stdout, broken.stderr.include?("まとめます")]).to eq([2, "", true])
    end
  end

  requirement "review は、答えの形やファイルや保存先や秒数が正しくないと、理由を標準エラーに出して終了コード2で終わる" do
    it "配列でない答えと読めないファイルと保存先と数でない秒数で終わる" do
      world.write("repo/app/a.rb", "x = 2\n")

      answer("first", findings: nil)
      no_list = run_review
      expect([no_list.exit_code, no_list.stdout, no_list.stderr.empty?]).to eq([2, "", false])

      answer("first", findings: ["空が通る"])
      not_objects = run_review
      expect([not_objects.exit_code, not_objects.stdout]).to eq([2, ""])

      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      answer("confirm", decisions: ["空が通る"])
      bad_decisions = run_review
      expect([bad_decisions.exit_code, bad_decisions.stdout]).to eq([2, ""])

      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "r", required: false }])
      missing = run_review(plan: world.path("none.yml"))
      expect([missing.exit_code, missing.stdout, missing.stderr.empty?]).to eq([2, "", false])

      unwritable = run_review("--save-result", world.path("no/such/result.json"))
      expect([unwritable.exit_code, unwritable.stdout, unwritable.stderr.empty?]).to eq([2, "", false])

      bad_seconds = run_review(env: { "REVIEW_AI_TIMEOUT_SECONDS" => "abc" })
      expect([bad_seconds.exit_code, bad_seconds.stdout, bad_seconds.stderr.empty?]).to eq([2, "", false])
    end
  end

  requirement "review は、GATE_FILES があると、並べたファイルの差分だけを AI に渡す" do
    it "並べたファイルの差分だけを指示文に載せる" do
      world.write("repo/app/b.rb", "y = 1\n")
      world.git(repo, "add", "app/b.rb")
      world.git(repo, "commit", "-q", "-m", "b")
      world.write("repo/app/a.rb", "x = 2\n")
      world.write("repo/app/b.rb", "y = 2\n")

      run_review(env: { "GATE_FILES" => "app/b.rb" })

      expect(prompt("first")).to include("diff --git a/app/b.rb", "y = 2")
      expect(prompt("first")).not_to include("app/a.rb")

      run_review
      expect(prompt("first")).to include("diff --git a/app/a.rb", "diff --git a/app/b.rb")
    end
  end

  requirement "review は、使い方を聞かれると、何をする道具かを1行目に出す" do
    it "4つの道具の --help の1行目に道具の名前を出す" do
      %w[check-comments review review-plan].each do |name|
        run = world.run([File.join(ROOT, name), "--help"])
        expect(run.exit_code).to eq 0
        expect(run.stdout.lines.first).to start_with(name)
      end
      measure = world.run([MEASURE, "--help"])
      expect(measure.exit_code).to eq 0
      expect(measure.stdout.lines.first).to start_with("measure")
    end
  end
end
