require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "criteria"
RSpec.part do
  ROOT = File.join(Sandbox::DOTFILES, "harness/tools/review")
  ROLE_MARKERS = %w[first adversarial confirm].to_h { |role| [File.readlines(File.join(ROOT, "prompts", "#{role}.md"), chomp: true).first, role] }
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }
  def review_a_changed_file(**answers)
    repo = sandbox.git_repository("repo")
    sandbox.write("repo/a.rb", "x = 1\n")
    sandbox.git(repo, "add", ".")
    sandbox.git(repo, "commit", "-q", "-m", "first")
    sandbox.write("repo/a.rb", "x = 2\n")
    sandbox.write("plan.yml", "title: 入力の直し\n")
    sandbox.write("criteria.yml", "criteria:\n- name: 価値がある\n  items:\n  - role: #{Review::Criteria::ROLES[:first]}\n    text: 目的を満たしている\n")
    sandbox.fake_claude("claude-answer", roles: ROLE_MARKERS)
    answers.each { |role, answer| sandbox.write("ai/#{role}.json", JSON.generate(answer)) }
    sandbox.write("bin/claude", <<~'SH', executable: true)
      #!/bin/sh
      prompt=$(cat)
      tools=$(printf '%s\n' "$*" | sed 's/.*--tools \([^ ]*\).*/\1/')
      printf '%s\n' "$prompt" | head -1 | sed "s/$/ $tools/" >> ../tools.log
      printf '%s\n' "$prompt" | claude-answer
    SH
    env = %w[REVIEW_AI GATE_FILES CLAUDE_GO].to_h { [it, nil] }
    sandbox.run([File.join(ROOT, "run_for_tests.rb"), "--plan", "../plan.yml", "--criteria", "../criteria.yml", "--save-result", "../result.json"], env:, chdir: repo)
  end
  requirement "claude が使用量を返すと、review は、保存する JSON の spendings に、呼び出しごとの役と使用量を入れる" do
    it "入れる" do
      usage = { "claude-sonnet-5-5" => { "outputTokens" => 12 } }
      answer = { type: "result", structured_output: { findings: [] }, modelUsage: usage }
      result = review_a_changed_file(first: answer, adversarial: answer)
      expect(result.exit_code).to eq 0
      expect(JSON.parse(sandbox.read("result.json"))["spendings"]).to contain_exactly({ "role" => "first", "modelUsage" => usage }, { "role" => "adversarial", "modelUsage" => usage })
    end
  end
  requirement "review は、指摘を確かめる claude に検索の道具を、差分を読む claude に Read だけを渡す" do
    it "渡す" do
      finding = { findings: [{ file: "a.rb", line: 1, text: "空が通る" }] }
      review_a_changed_file(first: finding, adversarial: { findings: [] }, confirm: { decisions: [{ finding: "F1", scene: "", trace: [], reason: "起きない", required: false }] })
      expect(sandbox.read("tools.log").lines(chomp: true)).to contain_exactly(*ROLE_MARKERS.map { |marker, role| "#{marker} #{role == "confirm" ? "Read,Grep,Glob" : "Read"}" })
    end
  end
end
