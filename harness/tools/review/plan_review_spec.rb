require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  let(:command) { File.join(__dir__, "review-plan") }
  let(:world) { Sandbox.new }
  let(:repo) { world.git_repository("repo") }

  before do
    world.fake_claude("fake-claude", roles: { "# 役: 計画のレビュー" => "plan" })
    world.write("repo/app/a.rb", "a\n")
    world.write("repo/app/new.rb", "new\n")
    world.write("repo/app/skip.log", "skip\n")
    world.write("repo/.gitignore", "*.log\n")
    world.git(repo, "add", "app/a.rb", ".gitignore")
  end

  after { world.cleanup }

  def plan(spec: %w[一 二], scope: %w[app/** lib/**]) = "title: 題\npurpose: 目的\nscope:\n#{scope.map { "  - #{it}\n" }.join}spec:\n#{spec.map { "  - #{it}\n" }.join}design:\n  - 設計\n"

  def finding(place, text) = { place:, text:, required: true, reason: "理由", evidence: "計画" }

  def review(now, answer: { findings: [] }, previous_plan: nil, previous_required: [])
    world.write("plan.yml", now)
    world.write("ai/plan.json", JSON.generate(answer))
    args = ["--save-result", world.path("result.json")]
    if previous_plan
      findings = previous_required.each_with_index.map { |text, i| { id: "F#{i + 1}", place: "仕様 1", text: } }
      world.write("previous.json", JSON.generate(plan: previous_plan, findings:, decisions: findings.map { { finding: it[:id], required: true, reason: "x" } }))
      args += ["--previous", world.path("previous.json")]
    end
    world.run([command, world.path("plan.yml"), *args], env: { "REVIEW_AI" => world.path("bin/fake-claude") }, chdir: repo)
  end

  def prompt = world.read("ai/plan.prompt")
  def saved = JSON.parse(world.read("result.json"))

  requirement "review は、範囲の glob ごとに当たるファイルを指示文に並べ、指摘を1回で出し切るよう求める" do
    it "追跡中と未追跡のファイルを並べ、無視したファイルは外し、当たらない glob はまだ無いと書く" do
      expect(review(plan).stdout).to eq("pass\n")
      expect(prompt).to include("- app/**:\n  - app/a.rb\n  - app/new.rb\n- lib/**: 当たるファイルはまだ無い\n", "この1回の答えにすべて並べる")
      expect(prompt).not_to include("skip.log", "## 2回目から", "前の回の必須の指摘\n")
      expect(saved.keys).to eq(%w[findings decisions])
    end
  end

  requirement "review は、前の回の必須の指摘が直っていないか答えが無い時、必須の指摘に残して不合格にする" do
    it "直った指摘は通し、残りを不合格にして、直ったかと理由を保存する" do
      result = review(plan, previous_plan: plan(spec: %w[古い 二]), previous_required: %w[甲 乙 丙],
                            answer: { findings: [], previous: [{ finding: "F1", fixed: true, reason: "直した" }, { finding: "F2", fixed: false, reason: "残る" }] })
      expect(result.exit_code).to eq(1)
      expect(result.stdout).to include("乙 (not fixed since the previous round: 残る)", "丙 (not fixed since the previous round: no answer from the AI)")
      expect(result.stdout).not_to include("甲")
      expect(saved["previous"].map { it.values_at("finding", "fixed", "reason") }).to eq([["F1", true, "直した"], ["F2", false, "残る"], ["F3", false, "no answer from the AI"]])
      expect(prompt).to include("## 2回目から", "-  - 古い\n+  - 一\n", "元に戻すよう求める新しい指摘は、required を false", '"text":"甲"')
    end
  end

  requirement "review は、前の回から変わっていない箇条を指す新しい指摘を、任意にする" do
    it "変わっていない箇条は任意にし、変わった箇条と、箇条を指さない指摘は必須のままにする" do
      result = review(plan(spec: %w[直した 二]), previous_plan: plan, answer: { findings: [finding("仕様 1", "変えた"), finding("仕様 2", "同じ"), finding("仕様（足す）", "足す"), finding("目的", "目的の指摘")], previous: [] })
      expect(result.stdout).to include("変えた", "足す", "目的の指摘")
      expect(result.stdout).not_to include("同じ")
      expect(saved["decisions"][1]["reason"]).to include("unchanged since the previous round")
    end
  end

  requirement "review は、前の回の必須の指摘が無く計画の文が同じなら、AI を呼ばずに合格にする" do
    it "合格にする" do
      expect(review(plan, previous_plan: plan).stdout).to eq("pass\n")
      expect(File).not_to exist(world.path("ai/plan.prompt"))
      expect(saved).to eq("findings" => [], "decisions" => [], "previous" => [])
    end
  end
end
