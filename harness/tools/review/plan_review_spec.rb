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

  requirement "review は、計画の範囲の glob ごとに当たる追跡中と未追跡のファイルを並べ、無視するファイルは外し、当たらない glob は無いと書く" do
    it "並べる" do
      expect(review(plan).exit_code).to eq 0
      lines = prompt.lines(chomp: true)
      expect(lines.map(&:strip)).to include("- app/a.rb", "- app/new.rb")
      expect(lines.find { it.start_with?("- lib/**") }).not_to include("app/")
      expect(prompt).not_to include("skip.log")
      expect(saved.keys).to contain_exactly("findings", "decisions")
    end
  end

  requirement "review は、review-plan で、git のリポジトリでないフォルダでも計画をレビューする" do
    it "範囲のファイルを省いて続ける" do
      outside = world.path("outside")
      Dir.mkdir(outside)
      world.write("plan.yml", plan)
      world.write("ai/plan.json", JSON.generate(findings: []))
      run = world.run([command, world.path("plan.yml")], env: { "REVIEW_AI" => world.path("bin/fake-claude") }, chdir: outside)
      expect([run.exit_code, prompt.include?("## 範囲に当たるファイル")]).to eq([0, false])
    end
  end

  requirement "review は、前の回の必須の指摘が直っていないか答えが無い時、必須の指摘に残して不合格にする" do
    it "直った指摘は通し、残りを不合格にして、直ったかと理由を保存する" do
      result = review(plan, previous_plan: plan(spec: %w[古い 二]), previous_required: %w[甲 乙 丙],
                            answer: { findings: [], previous: [{ finding: "F1", fixed: true, reason: "直した" }, { finding: "F2", fixed: false, reason: "残る" }] })
      expect(result.exit_code).to eq 1
      expect(result.stdout).to include("乙", "残る", "丙")
      expect(result.stdout).not_to include("甲")
      expect(saved["previous"].map { it.values_at("finding", "fixed") }).to eq([["F1", true], ["F2", false], ["F3", false]])
      expect(saved["previous"][0]["reason"]).to include("直した")
      expect(saved["previous"][1]["reason"]).to include("残る")
      expect(prompt).to include("古い", "一", "甲")
    end
  end

  requirement "review は、前の回から変わっていない箇条を指す新しい指摘を、任意にする" do
    it "変わっていない箇条は任意にし、変わった箇条と、箇条を指さない指摘は必須のままにする" do
      result = review(plan(spec: %w[直した 二]), previous_plan: plan, answer: { findings: [finding("仕様 1", "変えた"), finding("仕様 2", "同じ"), finding("仕様（足す）", "足す"), finding("目的", "目的の指摘")], previous: [] })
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

  requirement "review は、review-plan で、計画が無いか前の結果や答えの形が崩れているか保存先に書けないか秒数が数でないと終了コード2で終わる" do
    it "計画が無い・前の結果が読めない・答えの形が違う・保存先に書けない・秒数が数でない時に標準出力を空にして終わる" do
      env = { "REVIEW_AI" => world.path("bin/fake-claude"), "REVIEW_AI_TIMEOUT_SECONDS" => "30" }
      missing = world.run([command, world.path("none.yml")], env:, chdir: repo)
      world.write("plan.yml", plan)
      world.write("previous.json", "[]")
      bad_previous = world.run([command, world.path("plan.yml"), "--previous", world.path("previous.json")], env:, chdir: repo)
      world.write("ai/plan.json", { findings: nil }.to_json)
      bad_shape = world.run([command, world.path("plan.yml")], env:, chdir: repo)
      world.write("ai/plan.json", { findings: [{ place: 1, text: "x" }] }.to_json)
      bad_place = world.run([command, world.path("plan.yml")], env:, chdir: repo)
      world.write("ai/plan.json", { findings: [{ place: "仕様 1", text: 1 }] }.to_json)
      bad_text = world.run([command, world.path("plan.yml")], env:, chdir: repo)
      world.write("ai/plan.json", JSON.generate(findings: []))
      unwritable = world.run([command, world.path("plan.yml"), "--save-result", world.path("no/such/out.json")], env:, chdir: repo)
      bad_seconds = world.run([command, world.path("plan.yml")], env: env.merge("REVIEW_AI_TIMEOUT_SECONDS" => "abc"), chdir: repo)
      expect([missing, bad_previous, bad_shape, bad_place, bad_text, unwritable, bad_seconds].map { |r| [r.exit_code, r.stdout.empty?, r.stderr.empty?] }).to eq([[2, true, false]] * 7)
    end
  end
end
