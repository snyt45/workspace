require_relative "review_world"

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
end
