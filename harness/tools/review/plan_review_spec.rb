require_relative "review_world"

RSpec.part do
  include_context "review world"

  before do
    world.write("repo/app/a.rb", "a\n")
    world.write("repo/app/new.rb", "new\n")
    world.write("repo/app/skip.log", "skip\n")
    world.write("repo/.gitignore", "*.log\n")
    world.git(repo, "add", "app/a.rb", ".gitignore")
  end

  def plan(spec: %w[一 二], scope: %w[app/** lib/**]) = "title: 題\npurpose: 目的\nscope:\n#{scope.map { "  - #{it}\n" }.join}spec:\n#{spec.map { "  - #{it}\n" }.join}design:\n  - 設計\n"
  def finding(place, text) = { place:, text:, required: true, reason: "理由", evidence: "計画" }

  def review(now, reply: { findings: [] }, previous_plan: nil, previous_required: [])
    world.write("plan.yml", now)
    answer("plan", reply)
    args = ["--save-result", world.path("result.json")]
    if previous_plan
      findings = previous_required.each_with_index.map { |text, i| { id: "F#{i + 1}", place: "仕様 1", text: } }
      world.write("previous.json", JSON.generate(plan: previous_plan, findings:, decisions: findings.map { { finding: it[:id], required: true, reason: "x" } }))
      args += ["--previous", world.path("previous.json")]
    end
    run_review(*args, criteria: nil)
  end

  requirement "review は、計画の範囲の glob ごとに当たる追跡中と未追跡のファイルを並べ、無視するファイルは外し、当たらない glob は無いと書く" do
    it "並べる" do
      expect(review(plan).exit_code).to eq 0
      lines = prompt("plan").lines(chomp: true)
      expect(lines.map(&:strip)).to include("- app/a.rb", "- app/new.rb")
      expect(lines.find { it.start_with?("- lib/**") }).not_to include("app/")
      expect(prompt("plan")).not_to include("skip.log")
      expect(saved.keys).to contain_exactly("findings", "decisions")
    end
  end

  requirement "review は、計画のレビューで、git のリポジトリでないフォルダでも計画をレビューする" do
    it "範囲のファイルを省いて続ける" do
      outside = world.path("outside")
      Dir.mkdir(outside)
      world.write("plan.yml", plan)
      run = run_review(criteria: nil, chdir: outside)
      expect([run.exit_code, prompt("plan").include?("## 範囲に当たるファイル")]).to eq([0, false])
    end
  end

  requirement "review は、前の回の必須の指摘が直っていないか答えが無い時、必須の指摘に残して不合格にする" do
    it "直った指摘は通し、残りを不合格にして、直ったかと理由を保存する" do
      result = review(plan, previous_plan: plan(spec: %w[古い 二]), previous_required: %w[甲 乙 丙],
                            reply: { findings: [], previous: [{ finding: "F1", fixed: true, reason: "直した" }, { finding: "F2", fixed: false, reason: "残る" }] })
      expect(result.exit_code).to eq 1
      expect(result.stdout).to include("乙", "残る", "丙")
      expect(result.stdout).not_to include("甲")
      expect(saved["previous"].map { it.values_at("finding", "fixed") }).to eq([["F1", true], ["F2", false], ["F3", false]])
      expect(saved["previous"][0]["reason"]).to include("直した")
      expect(saved["previous"][1]["reason"]).to include("残る")
      expect(prompt("plan")).to include("古い", "一", "甲")
    end
  end

  requirement "review は、前の回から変わっていない箇条を指す新しい指摘を、任意にする" do
    it "変わっていない箇条は任意にし、変わった箇条と、箇条を指さない指摘は必須のままにする" do
      result = review(plan(spec: %w[直した 二]), previous_plan: plan, reply: { findings: [finding("仕様 1", "変えた"), finding("仕様 2", "同じ"), finding("仕様（足す）", "足す"), finding("目的", "目的の指摘")], previous: [] })
      expect(result.stdout).to include("変えた", "足す", "目的の指摘")
      expect(result.stdout).not_to include("同じ")
      expect(saved["decisions"].map { it["required"] }).to eq([true, false, true, true])
      expect(saved["decisions"][1]["reason"]).to include("理由")
    end
  end

  requirement "review は、前の回の必須の指摘が無く計画の文が同じなら、AI を呼ばずに合格にする" do
    it "合格にする" do
      expect(review(plan, previous_plan: plan).exit_code).to eq 0
      expect(File).not_to exist(world.path("ai/plan.prompt"))
      expect(saved).to eq("findings" => [], "decisions" => [], "previous" => [])
    end
  end

  requirement "review は、計画の必須の指摘に引いた物が無いと任意にし、必須の指摘があるなら場所と文を出して不合格にする" do
    it "引いた物がある指摘は不合格で場所と文を出し、無い指摘は任意にして理由に残す" do
      result = review(plan, reply: { findings: [
        finding("仕様 1", "目的に反する").merge(evidence: "計画 目的", reason: "理由甲"),
        finding("仕様 2", "細部が決まっていない").merge(evidence: "", reason: "理由乙")
      ] })
      expect(result.exit_code).to eq 1
      expect(result.stdout).to include("仕様 1", "目的に反する")
      expect(result.stdout).not_to include("細部が決まっていない")
      expect(saved["decisions"].map { it["required"] }).to eq([true, false])
      expect(saved["decisions"][0]["reason"]).to include("理由甲")
      expect(saved["decisions"][1]["reason"]).to include("理由乙")
    end
  end

  requirement "review は、計画のレビューで、AI の答えの形が崩れていると終了コード2で終わる" do
    it "配列が無い答えと、場所や文が文字列でない指摘で、標準出力を空にして終わる" do
      results = [nil, [{ place: 1, text: "x" }], [{ place: "仕様 1", text: 1 }]].map { review(plan, reply: { findings: it }) }
      expect(results.map { |r| [r.exit_code, r.stdout.empty?, r.stderr.empty?] }).to eq([[2, true, false]] * 3)
    end
  end
end
