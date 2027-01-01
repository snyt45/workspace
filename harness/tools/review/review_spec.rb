require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "../lib/change"
require_relative "../lib/plan"
require_relative "diff_review"

RSpec.part do
  let(:world) { Sandbox.new }
  let(:repo) { world.git_repository("repo") }
  let(:roles) do
    %w[finder confirm plan].to_h do |role|
      [File.readlines(File.join(Sandbox::DOTFILES, "harness/tools/review/prompts/#{role}.md"), chomp: true).first, role]
    end
  end
  let(:plan_text) { "title: 題\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 空が弾かれる\ndesign:\n  - 既存に足す\n" }

  before do
    world.write("plan.yml", plan_text)
    world.fake_claude("fake-claude", roles:)
    answer("finder", findings: [])
    answer("confirm", decisions: [])
    world.write("repo/app/a.rb", "x = 1\n")
    world.git(repo, "add", "app/a.rb")
    world.git(repo, "commit", "-q", "-m", "app/a.rb")
  end

  after { world.cleanup }

  around do |example|
    saved = %w[REVIEW_AI REVIEW_AI_TIMEOUT_SECONDS].to_h { [it, ENV[it]] }
    ENV["REVIEW_AI"] = world.path("bin/fake-claude")
    ENV["REVIEW_AI_TIMEOUT_SECONDS"] = "30"
    example.run
  ensure
    saved&.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def answer(role, data) = world.write("ai/#{role}.json", JSON.generate(data))

  def run_review
    plan = Plan.read(File.read(world.path("plan.yml"), encoding: "UTF-8"))
    repo_object = Repo.new(repo)
    change = Change.new(repo_object, from: "HEAD", tree: repo_object.tree_now)
    Review::DiffReview.new(plan:, change:).call
  end

  requirement "review は、任意の指摘だけなら合格にし、答えの無い指摘と真偽でない答えは不合格にする" do
    it "任意の指摘だけなら合格にし、答えの無い指摘と真偽でない答えは指摘を示して不合格にする" do
      answer("finder", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      world.write("repo/app/a.rb", "x = 2\n")
      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "起きない", required: false }])
      ok = run_review
      expect(ok.passed?).to be true
      answer("confirm", decisions: [])
      missing = run_review
      expect([missing.passed?, missing.required_lines.join.include?("app/a.rb:1")]).to eq([false, true])
      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [], reason: "起きない", required: "no" }])
      wrong = run_review
      expect([wrong.passed?, wrong.required_lines.join.include?("app/a.rb:1")]).to eq([false, true])
    end
  end
end
