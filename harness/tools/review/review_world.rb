require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

module ReviewWorld
  ROOT = File.join(Sandbox::DOTFILES, "harness/tools/review")
  ROLE_MARKERS = %w[first adversarial confirm plan].to_h { |role| [File.readlines(File.join(ROOT, "prompts", "#{role}.md"), chomp: true).first, role] }
  PLAN = "title: 題\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 空が弾かれる\ndesign:\n  - 既存に足す\n"
end

RSpec.shared_context "review world" do
  let(:world) { Sandbox.new }
  let(:repo) { world.git_repository("repo") }
  let(:review_env) { { "REVIEW_AI" => world.path("bin/fake-claude"), "REVIEW_AI_TIMEOUT_SECONDS" => "30", "GATE_FILES" => nil } }
  let(:role_markers) { ReviewWorld::ROLE_MARKERS }
  after { world.cleanup }
  before do
    world.fake_claude("fake-claude", roles: role_markers)
    %w[first adversarial plan].each { answer(it, findings: []) }
    answer("confirm", decisions: [])
  end

  def answer(role, data) = world.write("ai/#{role}.json", JSON.generate(data))
  def prompt(role) = world.read("ai/#{role}.prompt")
  def saved = JSON.parse(world.read("result.json"))

  def commit(path, text)
    world.write("repo/#{path}", text)
    world.git(repo, "add", path)
    world.git(repo, "commit", "-q", "-m", path)
  end

  def run_review(*args, env: {}, plan: world.path("plan.yml"), criteria: world.path("criteria.yml"), chdir: repo)
    command = [File.join(ReviewWorld::ROOT, "run_for_tests.rb"), "--plan", plan, *(["--criteria", criteria] if criteria), *args]
    world.run(command, env: review_env.merge(env), chdir:)
  end
end
