require_relative "review_world"

RSpec.part do
  include_context "review world"

  before do
    world.write("plan.yml", ReviewWorld::PLAN)
    commit("app/a.rb", "x = 1\n")
  end

  requirement "review は、必須の指摘が無く全ての指摘に真偽の答えがあるなら合格にし、答えが無いか真偽でない指摘は不合格にする" do
    it "任意の指摘だけなら合格にし、答えの無い指摘と真偽でない答えは指摘を示して不合格にする" do
      answer("finder", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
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
      answer("finder", findings: %w[app/none.rb app/a.rb app/a.rb].map { { file: it, line: 1, text: "一" } })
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
      world.write("ai/finder.fail", "boom")
      failed = run_review
      File.delete(world.path("ai/finder.fail"))
      world.write("ai/finder.slow", "")
      slow = run_review(env: { "REVIEW_AI_TIMEOUT_SECONDS" => "1" })
      File.delete(world.path("ai/finder.slow"))
      world.write("ai/finder.json", "まとめます。\n{\"findings\":[]}")
      broken = run_review
      expect([failed, slow, broken].map { |r| [r.exit_code, r.stdout.empty?, r.stderr.empty?] }).to eq([[2, true, false]] * 3)
      expect(failed.stderr).to include("boom")
      expect(broken.stderr).to include("まとめます")
    end
  end

  requirement "review は、リポジトリの一番上に .review-criteria.yml がある時は基準の文を置き換え先に替え、無い時は共通の基準を変えずに渡す" do
    it "置き換えた文だけを確認項目に渡す" do
      world.write("repo/.review-criteria.yml", "replace:\n- from: 計画の目的を満たしている\n  to: 置き換えた確認項目\n")
      replaced = run_review
      expect([replaced.exit_code, prompt("finder").include?("- 置き換えた確認項目")]).to eq([0, true])
      expect(prompt("finder")).not_to include("- 計画の目的を満たしている")
      expect(prompt("finder")).to include("- 責務が分かれている")
      File.delete(world.path("repo/.review-criteria.yml"))
      original = run_review
      expect([original.exit_code, prompt("finder").include?("- 計画の目的を満たしている")]).to eq([0, true])
      expect(prompt("finder")).not_to include("置き換えた確認項目")
    end
  end

  requirement "review は、.review-criteria.yml の形が決まりと違うか置き換え元の文が共通の基準に無い時は、理由を出して失敗する" do
    it "合格にせず、理由を標準エラーに出す" do
      world.write("repo/app/a.rb", "x = 2\n")
      malformed = ["replace: [", "replace: 1", "- 1", "replace:\n- from: 計画の目的を満たしている\n", "replace:\n- from: 1\n  to: 2\n", "other: []"]
      shapes = malformed.map do |yaml|
        world.write("repo/.review-criteria.yml", yaml)
        run_review
      end
      world.write("repo/.review-criteria.yml", "replace:\n- from: 無い文\n  to: 置き換え先\n")
      missing = run_review
      results = shapes + [missing]
      expect(results.map { [it.exit_code, it.stdout.empty?, it.stderr.empty?] }).to eq([[2, true, false]] * results.size)
      expect(missing.stderr).to include("無い文")
    end
  end
end
