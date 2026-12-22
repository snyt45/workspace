require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  let(:gate) { File.join(__dir__, "gate") }
  let(:world) { Sandbox.new }
  let(:repo) { world.git_repository("repo") }

  before do
    world.fake_claude("fake-claude", roles: { "# 役: 計画のレビュー" => "plan" })
    world.write("repo/a.txt", "a\n")
    world.git(repo, "add", ".")
    world.git(repo, "commit", "-q", "-m", "first")
  end

  after { world.cleanup }

  def start(spec, answer)
    world.write("plan.yml", "title: 題\npurpose: 目的\nscope:\n  - a.txt\nspec:\n  - #{spec}\ndesign:\n  - 設計\n")
    world.write("ai/plan.json", JSON.generate(answer))
    world.run([gate, "start", world.path("plan.yml")], env: { "REVIEW_AI" => world.path("bin/fake-claude") }, chdir: repo)
  end

  requirement "gate は、同じ計画の start の打ち直しで、前の回の結果を渡し、直ったかを1行ずつ出す" do
    it "不合格の回の結果を次の回に渡し、直っていない間は開かず、直れば開く" do
      first = start("前", { findings: [{ place: "仕様 1", text: "甲", required: true, reason: "r", evidence: "e" }] })
      expect(first.stderr).not_to include("previous finding")

      second = start("後", { findings: [], previous: [{ finding: "F1", fixed: false, reason: "残る" }] })
      expect(second.exit_code).to eq(1)
      expect(second.stderr).to include("previous finding not fixed: (仕様 1) 甲\n")
      expect(second.stdout).to be_empty

      third = start("後2", { findings: [], previous: [{ finding: "F1", fixed: true, reason: "直した" }] })
      expect(third.stdout).to include("opened: 題", "previous finding fixed: (仕様 1) 甲\n")
    end
  end
end
