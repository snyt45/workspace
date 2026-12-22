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
      expect(result.stdout).to include("乙", "残る", "丙")
      expect(result.stdout).not_to include("甲")
      expect(saved["previous"].map { it.values_at("finding", "fixed") }).to eq([["F1", true], ["F2", false], ["F3", false]])
      expect(saved["previous"][0]["reason"]).to include("直した")
      expect(saved["previous"][1]["reason"]).to include("残る")
      expect(prompt).to include("-  - 古い\n+  - 一\n", '"text":"甲"')
    end
  end

  requirement "review は、前の回から変わっていない箇条を指す新しい指摘を、任意にする" do
    it "変わっていない箇条は任意にし、変わった箇条と、箇条を指さない指摘は必須のままにする" do
      result = review(plan(spec: %w[直した 二]), previous_plan: plan, answer: { findings: [finding("仕様 1", "変えた"), finding("仕様 2", "同じ"), finding("仕様（足す）", "足す"), finding("目的", "目的の指摘")], previous: [] })
      expect(result.stdout).to include("変えた", "足す", "目的の指摘")
      expect(result.stdout).not_to include("同じ")
      expect(saved["decisions"][1]["required"]).to be false
      expect(saved["decisions"][1]["reason"]).to include("理由")
    end
  end

  requirement "review は、前の回の必須の指摘が無く計画の文が同じなら、AI を呼ばずに合格にする" do
    it "合格にする" do
      expect(review(plan, previous_plan: plan).stdout).to eq("pass\n")
      expect(File).not_to exist(world.path("ai/plan.prompt"))
      expect(saved).to eq("findings" => [], "decisions" => [], "previous" => [])
    end
  end

  requirement "review は、計画の必須の指摘に引いた物が無いと任意にし、必須の指摘があるなら場所と文を出して不合格にする" do
    it "引いた物がある指摘は不合格で場所と文を出し、無い指摘は任意にして理由に残す" do
      result = review(plan, answer: { findings: [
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

  requirement "review は、review-plan で、計画が無いか答えが JSON でないか保存先に書けないか秒数が数でないと終了コード2で終わる" do
    it "読めない計画と失敗した AI と JSON でない答えと書けない保存先と数でない秒数で標準出力を空にして終わる" do
      env = { "REVIEW_AI" => world.path("bin/fake-claude"), "REVIEW_AI_TIMEOUT_SECONDS" => "30" }
      missing = world.run([command, world.path("none.yml")], env:, chdir: repo)
      expect([missing.exit_code, missing.stdout, missing.stderr.empty?]).to eq([2, "", false])

      world.write("plan.yml", plan)
      world.write("ai/plan.fail", "boom")
      failed = world.run([command, world.path("plan.yml")], env:, chdir: repo)
      expect([failed.exit_code, failed.stdout, failed.stderr.empty?]).to eq([2, "", false])
      File.delete(world.path("ai/plan.fail"))

      world.write("ai/plan.json", "[1,2]")
      broken = world.run([command, world.path("plan.yml")], env:, chdir: repo)
      expect([broken.exit_code, broken.stdout, broken.stderr.empty?]).to eq([2, "", false])

      world.write("ai/plan.json", JSON.generate(findings: []))
      unwritable = world.run([command, world.path("plan.yml"), "--save-result", world.path("no/such/out.json")], env:, chdir: repo)
      expect([unwritable.exit_code, unwritable.stdout, unwritable.stderr.empty?]).to eq([2, "", false])

      bad_seconds = world.run([command, world.path("plan.yml")], env: env.merge("REVIEW_AI_TIMEOUT_SECONDS" => "abc"), chdir: repo)
      expect([bad_seconds.exit_code, bad_seconds.stdout, bad_seconds.stderr.empty?]).to eq([2, "", false])
    end
  end
end
