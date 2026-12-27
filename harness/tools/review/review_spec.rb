require "rbconfig"
require_relative "review_world"
require_relative "criteria"
require_relative "../lib/ai_answers"

RSpec.part do
  include_context "review world"

  CRITERIA = <<~YAML
    criteria:
    - name: 価値がある
      items:
      - role: 初見レビュー
        text: 目的を満たしている
    - name: 変更しやすい
      items:
      - role: 敵対的レビュー
        text: 責務が分かれている
  YAML

  before do
    world.write("plan.yml", ReviewWorld::PLAN)
    world.write("criteria.yml", CRITERIA)
    commit("app/a.rb", "x = 1\n")
  end
  def scripted_ai(answers, seconds = {})
    roles = ReviewWorld::ROLE_MARKERS.map { |marker, role| { "marker" => marker, "role" => role } }
    world.write("ai-config.json", JSON.generate({ "roles" => roles, "answers" => answers, "seconds" => seconds }))
    world.write("bin/scripted-ai", "#!#{RbConfig.ruby}\n" + <<~RUBY, executable: true)
      require "json"
      prompt = STDIN.read
      config = JSON.parse(File.read(#{world.path("ai-config.json").inspect}))
      role = config["roles"].find { |it| prompt.include?(it["marker"]) }&.fetch("role") or exit 3
      log = ->(entry) do
        File.open(#{world.path("ai/calls.jsonl").inspect}, "a") do |file|
          file.flock(File::LOCK_EX)
          file.puts(JSON.generate(entry))
        end
      end
      log.("role" => role, "ids" => prompt.scan(/"id":"(F\\d+)"/).flatten, "prompt" => prompt)
      sleep config["seconds"].fetch(role, 0)
      log.("finished" => role)
      puts JSON.generate(config["answers"].fetch(role))
    RUBY
    world.path("bin/scripted-ai")
  end
  def starts_and_finishes = world.read("ai/calls.jsonl").lines.map { JSON.parse(it) }
  def call_log = starts_and_finishes.reject { it.key?("finished") }

  def running_after_each_entry
    starts_and_finishes.each_with_object([0]) { |entry, counts| counts << counts.last + (entry.key?("finished") ? -1 : 1) }
  end

  requirement "review は、差分を2つのレビューと確かめに渡し、指摘に id を振って結果を JSON に保存する" do
    it "初見と敵対的と確かめに差分を渡し、id と出所と確かめの答えを保存する" do
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "意図が読めない" }])
      answer("adversarial", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      answer("confirm", decisions: [
        { finding: "F1", scene: "2 が入る", trace: [{ file: "app/a.rb", line: 1, quote: "x = 2" }], reason: "目的に反する", required: true },
        { finding: "F2", scene: "", trace: [], reason: "起きない", required: false }
      ])
      world.write("repo/app/a.rb", "x = 2\n")
      run = run_review("--save-result", world.path("result.json"))
      expect(run.exit_code).to eq 1
      expect(run.stdout).to include("意図が読めない", "目的に反する")
      expect(run.stdout).not_to include("空が通る")
      expect(%w[first adversarial confirm].map { |role| prompt(role) }).to all(include("x = 2"))
      expect(saved["findings"]).to eq([
        { "id" => "F1", "by" => "first", "file" => "app/a.rb", "line" => 1, "text" => "意図が読めない" },
        { "id" => "F2", "by" => "adversarial", "file" => "app/a.rb", "line" => 1, "text" => "空が通る" }
      ])
      expect(saved["decisions"].map { it.slice("finding", "required", "scene", "reason") }).to eq([
        { "finding" => "F1", "required" => true, "scene" => "2 が入る", "reason" => "目的に反する" },
        { "finding" => "F2", "required" => false, "scene" => "", "reason" => "起きない" }
      ])
      expect(saved["decisions"][0]["trace"]).to eq([{ "file" => "app/a.rb", "line" => 1, "quote" => "x = 2" }])
    end
  end

  requirement "review は、必須の指摘が無く全ての指摘に真偽の答えがあるなら合格にし、答えが無いか真偽でない指摘は不合格にする" do
    it "任意の指摘だけなら合格にし、答えの無い指摘と真偽でない答えは指摘を示して不合格にする" do
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      world.write("repo/app/a.rb", "x = 2\n")
      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "起きない", required: false }])
      ok = run_review
      expect([ok.exit_code, ok.stdout.empty?]).to eq([0, false])
      answer("confirm", decisions: [])
      missing = run_review
      expect([missing.exit_code, missing.stdout.include?("app/a.rb:1")]).to eq([1, true])
      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "起きない", required: "no" }])
      wrong = run_review
      expect([wrong.exit_code, wrong.stdout.include?("app/a.rb:1")]).to eq([1, true])
    end
  end

  requirement "review は、必須の指摘の場所や引用が見つからなくても、必須のまま不合格にする" do
    it "無い場所・無い引用・足していない行の引用の指摘を、どれも必須のままにする" do
      answer("first", findings: %w[app/none.rb app/a.rb app/a.rb].map { { file: it, line: 1, text: "一" } })
      traces = [[{ file: "app/none.rb", line: 1, quote: "x = 2" }], [], [{ file: "app/a.rb", line: 1, quote: "x = 1" }]]
      answer("confirm", decisions: traces.each.with_index(1).map { |trace, i| { finding: "F#{i}", scene: "", trace:, reason: "甲", required: true } })
      world.write("repo/app/a.rb", "x = 2\n")
      run = run_review("--save-result", world.path("result.json"))
      expect([run.exit_code, saved["decisions"].map { it["required"] }]).to eq [1, [true, true, true]]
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
      expect([run.exit_code, run.stdout.include?("app/a.rb:1")]).to eq([1, true])
    end
  end

  requirement "review は、差分が大きいとファイル単位で分けて読み、収まる小さいファイルは前の部分に足す" do
    it "20,000 バイトを超える2つのファイルで2回読み、小さいファイルを足しても回が増えない" do
      ai = scripted_ai(
        "first" => { findings: [{ file: "app/big1.rb", line: 1, text: "空が通る" }] },
        "adversarial" => { findings: [] },
        "confirm" => { decisions: %w[F1 F2].map { { "finding" => it, "scene" => "", "trace" => [], "reason" => "r", "required" => false } } }
      )
      world.write("repo/app/big1.rb", "x" * 15_000)
      world.write("repo/app/big2.rb", "y" * 15_000)
      world.write("repo/app/small.rb", "z = 1\n")
      run = run_review("--save-result", world.path("result.json"), env: { "REVIEW_AI" => ai })
      first_calls = call_log.select { it["role"] == "first" }
      expect(run.exit_code).to eq 0
      expect(first_calls.size).to eq 2
      expect(first_calls.map { it["prompt"] }.join).to include("z = 1")
    end
  end

  requirement "review は、差分のレビューで AI に渡す仕事が8個を超えると、同時に8個まで動かし、1個終わるごとに次の1個を始める" do
    it "6部に分かれた差分の12個の仕事を、同時に8個まで動かし、遅い仕事を待たずに次を始め、12個の指摘を残す" do
      nothing_required = (1..12).map { { "finding" => "F#{it}", "scene" => "", "trace" => [], "reason" => "r", "required" => false } }
      found = { findings: [{ file: "app/big0.rb", line: 1, text: "空が通る" }] }
      ai = scripted_ai({ "first" => found, "adversarial" => found, "confirm" => { decisions: nothing_required } }, { "first" => 1, "adversarial" => 2 })
      6.times { world.write("repo/app/big#{it}.rb", "x" * 15_000) }
      run = run_review("--save-result", world.path("result.json"), env: { "REVIEW_AI" => ai })
      expect(run.exit_code).to eq 0
      expect(running_after_each_entry.max).to eq 8
      expect(running_after_each_entry[1..23].min).to be > 0
      expect(saved["findings"].map { it["by"] }).to eq(["first"] * 6 + ["adversarial"] * 6)
    end
  end

  requirement "review は、確認項目を役ごとに分け、役ごとの答えの形を指示文に JSON Schema で付ける" do
    it "担当の項目だけを見つける役に、AI が見る項目だけを確かめに渡し、答えの形を付ける" do
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "r", required: false }])
      world.write("repo/app/a.rb", "x = 2\n")
      run_review
      expect(prompt("first")).to include("目的を満たしている", JSON.generate(AiAnswers::FINDINGS))
      expect(prompt("first")).not_to include("責務が分かれている")
      expect(prompt("adversarial")).to include("責務が分かれている", JSON.generate(AiAnswers::FINDINGS))
      expect(prompt("adversarial")).not_to include("目的を満たしている")
      expect(prompt("confirm")).to include("目的を満たしている", "責務が分かれている", JSON.generate(AiAnswers::DECISIONS))
      expect(prompt("first") + prompt("adversarial")).not_to include("2回目から")
    end
  end

  requirement "review は、AI の呼び出しが失敗するか時間切れか答えが JSON でないと、理由を標準エラーに出して終了コード2で終わる" do
    it "失敗と時間切れと JSON でない答えで、標準出力に何も書かずに終わる" do
      world.write("repo/app/a.rb", "x = 2\n")
      world.write("ai/first.fail", "boom")
      failed = run_review
      File.delete(world.path("ai/first.fail"))
      world.write("ai/first.slow", "")
      slow = run_review(env: { "REVIEW_AI_TIMEOUT_SECONDS" => "1" })
      File.delete(world.path("ai/first.slow"))
      world.write("ai/first.json", "まとめます。\n{\"findings\":[]}")
      broken = run_review
      expect([failed, slow, broken].map { |r| [r.exit_code, r.stdout.empty?, r.stderr.empty?] }).to eq([[2, true, false]] * 3)
      expect(failed.stderr).to include("boom")
      expect(broken.stderr).to include("まとめます")
    end
  end

  requirement "review は、AI の答えの形が正しくないと、理由を標準エラーに出して終了コード2で終わる" do
    it "配列が無い答えと、文や場所が無い指摘で終わる" do
      world.write("repo/app/a.rb", "x = 2\n")
      answer("first", findings: nil)
      no_list = run_review
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: nil }])
      bad_text = run_review
      answer("first", findings: [{ file: nil, line: 1, text: "空が通る" }])
      bad_place = run_review
      expect([no_list, bad_text, bad_place].map { |r| [r.exit_code, r.stdout.empty?, r.stderr.empty?] }).to eq([[2, true, false]] * 3)
    end
  end

  requirement "review は、形の崩れた基準では合格にせず、0でない終了コードで終わる" do
    it "終わる" do
      world.write("repo/app/a.rb", "x = 2\n")
      results = ["criteria: [", "criteria: 1", "- 1", "criteria:\n- name: 1\n  items: []"].map do |yaml|
        world.write("criteria.yml", yaml)
        run_review
      end
      expect(results.map { |r| [r.exit_code.zero?, r.stdout.include?("pass")] }).to eq([[false, false]] * 4)
    end
  end

  requirement "review は、GATE_FILES があると、並べたファイルの差分だけを AI に渡す" do
    it "並べたファイルの差分だけを指示文に載せる" do
      commit("app/b.rb", "y = 1\n")
      world.write("repo/app/a.rb", "x = 2\n")
      world.write("repo/app/b.rb", "y = 2\n")
      run_review(env: { "GATE_FILES" => "app/b.rb" })
      expect(prompt("first")).to include("app/b.rb", "y = 2")
      expect(prompt("first")).not_to include("app/a.rb", "x = 2")
      run_review
      expect(prompt("first")).to include("app/a.rb", "x = 2", "app/b.rb", "y = 2")
    end
  end

  requirement "claude が使用量を返すと、review は、保存する JSON の spendings に、呼び出しごとの役と使用量を入れる" do
    it "入れる" do
      usage = { "claude-sonnet-5-5" => { "outputTokens" => 12 } }
      %w[first adversarial].each { answer(it, type: "result", structured_output: { findings: [] }, modelUsage: usage) }
      world.write("repo/app/a.rb", "x = 2\n")
      run = run_review("--save-result", world.path("result.json"))
      expect(run.exit_code).to eq 0
      expect(saved["spendings"]).to contain_exactly({ "role" => "first", "modelUsage" => usage }, { "role" => "adversarial", "modelUsage" => usage })
    end
  end

  requirement "review は、指摘を確かめる claude に検索の道具を、差分を読む claude に Read だけを渡す" do
    it "渡す" do
      world.write("bin/claude", <<~'SH', executable: true)
        #!/bin/sh
        prompt=$(cat)
        tools=$(printf '%s\n' "$*" | sed 's/.*--tools \([^ ]*\).*/\1/')
        printf '%s\n' "$prompt" | head -1 | sed "s/$/ $tools/" >> ../tools.log
        printf '%s\n' "$prompt" | fake-claude
      SH
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "起きない", required: false }])
      world.write("repo/app/a.rb", "x = 2\n")
      run_review(env: { "REVIEW_AI" => nil, "CLAUDE_GO" => nil })
      markers = ReviewWorld::ROLE_MARKERS.reject { |_, role| role == "plan" }
      expect(world.read("tools.log").lines(chomp: true)).to contain_exactly(*markers.map { |marker, role| "#{marker} #{role == "confirm" ? "Read,Grep,Glob" : "Read"}" })
    end
  end
end
