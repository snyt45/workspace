require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  requirement "claude が使用量を返すと、review は、保存する JSON の spendings に、呼び出しごとの役と使用量を入れる" do
    it "入れる" do
      repo = sandbox.git_repository("repo")
      sandbox.write("repo/a.rb", "x = 1\n")
      sandbox.git(repo, "add", ".")
      sandbox.git(repo, "commit", "-q", "-m", "first")
      sandbox.write("repo/a.rb", "x = 2\n")
      sandbox.write("plan.yml", "title: 入力の直し\n")
      sandbox.write("criteria.yml", "criteria:\n- name: 価値がある\n  items:\n  - role: 初見レビュー\n    text: 目的を満たしている\n")
      usage = { "claude-sonnet-5-5" => { "outputTokens" => 12 } }
      sandbox.fake_claude(roles: { "# 役: 初見レビュー" => "first", "# 役: 敵対的レビュー" => "adversarial" })
      %w[first adversarial].each { sandbox.write("ai/#{it}.json", JSON.generate(type: "result", structured_output: { findings: [] }, modelUsage: usage)) }

      review = File.join(Sandbox::DOTFILES, "harness/tools/review/review")
      env = %w[REVIEW_AI GATE_FILES CLAUDE_GO].to_h { [it, nil] }
      result = sandbox.run([review, "--plan", "../plan.yml", "--criteria", "../criteria.yml", "--save-result", "../result.json"], env:, chdir: repo)

      expect(result.stdout).to eq "pass\n"
      expect(JSON.parse(sandbox.read("result.json"))["spendings"]).to contain_exactly({ "role" => "first", "modelUsage" => usage }, { "role" => "adversarial", "modelUsage" => usage })
    end
  end
end
