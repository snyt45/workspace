require "json"
require "tmpdir"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  ROUND_ROOT = File.join(Sandbox::DOTFILES, "harness/tools/review")
  ROUND_REVIEW = File.join(ROUND_ROOT, "review")
  ROUND_PROMPTS = File.join(ROUND_ROOT, "prompts")
  ROUND_ROLES = %w[first adversarial confirm].to_h { |role| [File.readlines(File.join(ROUND_PROMPTS, "#{role}.md"), chomp: true).first, role] }
  ROUND_PLAN = "title: 題\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 古い\n  - 二\n  - 三\n  - 四\ndesign:\n  - 設計\n"
  ROUND_CRITERIA = "criteria:\n- name: 価値がある\n  items:\n  - role: 初見レビュー\n    text: 目的を満たしている\n  - role: 敵対的レビュー\n    text: 責務が分かれている\n"

  let(:world) { Sandbox.new }
  let(:repo) { world.git_repository("repo") }
  after { world.cleanup }

  before do
    world.write("plan.yml", ROUND_PLAN)
    world.write("criteria.yml", ROUND_CRITERIA)
    world.write("repo/app/a.rb", "x = 1\ny = 1\n")
    world.git(repo, "add", "app/a.rb")
    world.git(repo, "commit", "-q", "-m", "first")
    world.fake_claude("fake-claude", roles: ROUND_ROLES)
    answer("first", findings: [])
    answer("adversarial", findings: [])
    answer("confirm", decisions: [])
  end

  def answer(role, data) = world.write("ai/#{role}.json", JSON.generate(data))

  def prompt(role) = world.read("ai/#{role}.prompt")

  def saved = JSON.parse(world.read("result.json"))

  def run_review(*args, files: nil, plan: world.path("plan.yml"))
    world.run([ROUND_REVIEW, "--plan", plan, "--criteria", world.path("criteria.yml"), *args],
              env: { "REVIEW_AI" => world.path("bin/fake-claude"), "REVIEW_AI_TIMEOUT_SECONDS" => "30", "GATE_FILES" => files },
              chdir: repo)
  end

  def tree(paths)
    Dir.mktmpdir do |dir|
      env = { "GIT_INDEX_FILE" => File.join(dir, "index") }
      world.git(repo, "read-tree", "HEAD", env:)
      world.git(repo, "add", "-A", "--", *paths, env:)
      world.git(repo, "write-tree", env:)
    end
  end

  def previous_file(findings: [], decisions: [], plan: ROUND_PLAN, tree:)
    world.write("previous.json", JSON.generate("plan" => plan, "tree" => tree, "findings" => findings, "decisions" => decisions))
    world.path("previous.json")
  end

  def finding(id, text, line: 1) = { "id" => id, "by" => "first", "file" => "app/a.rb", "line" => line, "text" => text }

  def required(finding) = { "finding" => finding["id"], "required" => true, "reason" => "理由" }

  requirement "review は、初見と敵対の指示文で、指摘を1回の答えにすべて並べるよう求める" do
    it "求める" do
      world.write("repo/app/a.rb", "x = 2\ny = 1\n")
      expect(run_review.stdout).to eq("pass\n")
      expect(prompt("first")).to include("この1回の答えにすべて並べる")
      expect(prompt("adversarial")).to include("この1回の答えにすべて並べる")
      expect(prompt("first")).not_to include("2回目から")
    end
  end

  requirement "review は、前の回を渡されると初見と敵対に計画と差分の前の回からの分だけを渡す" do
    it "未追跡の変更と新しいファイルを含め、変わっていない計画の行は渡さない" do
      world.write("repo/app/a.rb", "x = 2\ny = 1\n")
      world.write("repo/app/u.rb", "u = 1\n")
      old_tree = tree(%w[app/a.rb app/u.rb])
      world.write("repo/app/a.rb", "x = 3\ny = 1\n")
      world.write("repo/app/u.rb", "u = 2\n")
      world.write("repo/app/new.rb", "n = 1\n")
      world.write("plan.yml", ROUND_PLAN.sub("古い", "新しい"))
      run_review("--previous", previous_file(tree: old_tree), "--save-result", world.path("result.json"),
                 files: "app/a.rb\napp/u.rb\napp/new.rb")
      both = prompt("first") + prompt("adversarial")
      expect(both).to include("## 前の回からの計画の差分", "-  - 古い\n+  - 新しい\n", "## 前の回からの差分")
      expect(both).to include("-x = 2\n+x = 3\n", "-u = 1\n+u = 2\n", "+n = 1\n")
      expect(prompt("first")).not_to include("## 計画", "title: 題")
      expect(saved).to eq("findings" => [], "decisions" => [], "previous" => [])
    end
  end

  requirement "review は、前の回の必須ごとに確かめ役へ直ったかを尋ね、直っていない指摘と答えの無い指摘を必須に残す" do
    it "直った指摘は通し、残った指摘で不合格にし、答えを保存する" do
      old_tree = tree(%w[app/a.rb])
      world.write("repo/app/a.rb", "x = 2\ny = 1\n")
      findings = [finding("F1", "前の指摘"), finding("F2", "残る指摘"), finding("F3", "答えの無い指摘")]
      previous = previous_file(findings:, decisions: findings.map { required(it) }, tree: old_tree)
      answer("confirm", decisions: [], previous: [{ "finding" => "F1", "fixed" => true, "reason" => "直した" }, { "finding" => "F2", "fixed" => false, "reason" => "残る" }])
      run = run_review("--previous", previous, "--save-result", world.path("result.json"), files: "app/a.rb")
      expect(run.exit_code).to eq 1
      expect(run.stdout).to include("残る指摘", "残る", "答えの無い指摘")
      expect(run.stdout).not_to include("前の指摘")
      expect(prompt("confirm")).to include("## 前の回の必須の指摘", "前の指摘", "残る指摘", "元に戻すよう求める新しい指摘は、required を false（任意）にする")
      expect(saved["previous"].map { it["fixed"] }).to eq([true, false, false])
      expect(saved["previous"].map { it["reason"] }).to eq(%w[直した 残る].push("no answer from the AI"))
      expect(saved["findings"].map { it["text"] }).to eq(%w[残る指摘 答えの無い指摘])
      expect(saved["decisions"].map { it["required"] }).to eq([true, true])
    end
  end

  requirement "review は、前の回から変わっていない行を指す新しい指摘を任意にし、理由に変わっていない行と書く" do
    it "足した行の指摘は必須のままにし、変わっていない行の指摘は任意にする" do
      old_tree = tree(%w[app/a.rb])
      world.write("repo/app/a.rb", "x = 2\ny = 1\n")
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "変わった行" }, { file: "app/a.rb", line: 2, text: "変わっていない行" }])
      answer("confirm", decisions: [
        { finding: "F1", scene: "", trace: [{ file: "app/a.rb", line: 1, quote: "x = 2" }], reason: "理由甲", required: true },
        { finding: "F2", scene: "", trace: [{ file: "app/a.rb", line: 2, quote: "y = 1" }], reason: "理由乙", required: true }
      ])
      run = run_review("--previous", previous_file(tree: old_tree), "--save-result", world.path("result.json"), files: "app/a.rb")
      expect(run.exit_code).to eq 1
      expect(run.stdout).to include("変わった行")
      expect(run.stdout).not_to include("変わっていない行")
      expect(saved["decisions"].map { it["required"] }).to eq([true, false])
      expect(saved["decisions"][1]["reason"]).to include("unchanged since the previous round", "理由乙")
    end
  end

  requirement "review は、日本語のパスと ++ で始まる足した行でも、変わっていない行を正しく分ける" do
    it "足した行は必須のまま、変わっていない行は任意にする" do
      world.write("repo/app/日本 file.rb", "x = 1\ny = 1\n")
      old_tree = tree(["app/日本 file.rb"])
      world.write("repo/app/日本 file.rb", "x = 2\n++ 見出し\ny = 1\n")
      answer("first", findings: [{ file: "app/日本 file.rb", line: 2, text: "足した行" }, { file: "app/日本 file.rb", line: 3, text: "変わっていない行" }])
      answer("confirm", decisions: [
        { finding: "F1", scene: "", trace: [{ file: "app/日本 file.rb", line: 2, quote: "++ 見出し" }], reason: "理由甲", required: true },
        { finding: "F2", scene: "", trace: [{ file: "app/日本 file.rb", line: 3, quote: "y = 1" }], reason: "理由乙", required: true }
      ])
      run = run_review("--previous", previous_file(tree: old_tree), "--save-result", world.path("result.json"), files: "app/日本 file.rb")
      expect(run.exit_code).to eq 1
      expect(run.stdout).to include("足した行")
      expect(run.stdout).not_to include("変わっていない行")
      expect(saved["decisions"].map { it["required"] }).to eq([true, false])
    end
  end
  requirement "review は、前の回の必須が無く計画も範囲のファイルも同じなら、AI を呼ばずに合格にする" do
    it "合格にする" do
      world.write("repo/app/a.rb", "x = 2\ny = 1\n")
      current = tree(%w[app/a.rb])
      run = run_review("--previous", previous_file(tree: current), "--save-result", world.path("result.json"), files: "app/a.rb")
      expect(run.stdout).to eq("pass\n")
      expect(Dir[world.path("ai/*.prompt")]).to be_empty
      expect(saved).to eq("findings" => [], "decisions" => [], "previous" => [])
    end
  end

  requirement "review は、直っていない前の回と新しい必須を結果に入れ、次の回も前の回の必須として読む" do
    it "次の回の確かめ役に両方の指摘を渡す" do
      old_tree = tree(%w[app/a.rb])
      world.write("repo/app/a.rb", "x = 2\ny = 1\n")
      old = finding("F1", "古い指摘")
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "新しい指摘" }])
      answer("confirm", decisions: [{ finding: "F1", scene: "", trace: [{ file: "app/a.rb", line: 1, quote: "x = 2" }], reason: "新", required: true }],
                       previous: [{ finding: "F1", fixed: false, reason: "残る" }])
      first = run_review("--previous", previous_file(findings: [old], decisions: [required(old)], tree: old_tree), "--save-result", world.path("result.json"), files: "app/a.rb")
      expect(first.exit_code).to eq 1
      expect(saved["findings"].map { it.values_at("id", "text") }).to eq([["F1", "新しい指摘"], ["F2", "古い指摘"]])
      expect(saved["previous"].map { it.values_at("finding", "fixed") }).to eq([["F1", false]])

      second_tree = tree(%w[app/a.rb])
      world.write("repo/app/a.rb", "x = 3\ny = 1\n")
      world.write("old.json", JSON.generate(saved.merge("plan" => world.read("plan.yml"), "tree" => second_tree)))
      File.delete(world.path("ai/confirm.prompt"))
      answer("first", findings: [])
      answer("confirm", decisions: [], previous: [{ finding: "F1", fixed: true, reason: "直した" }, { finding: "F2", fixed: true, reason: "直した" }])
      run_review("--previous", world.path("old.json"), files: "app/a.rb")
      expect(prompt("confirm")).to include("新しい指摘", "古い指摘")
    end
  end

  requirement "review は、前の回の必須の指摘が引用した行を今回の差分が足していなくても必須に残す" do
    it "直っていない前の回の指摘を、足した行の外でも必須に残す" do
      old_tree = tree(%w[app/a.rb])
      world.write("repo/app/a.rb", "x = 2\ny = 1\n")
      old = finding("F1", "前の指摘", line: 2)
      previous = previous_file(findings: [old], decisions: [required(old)], tree: old_tree)
      answer("confirm", decisions: [], previous: [{ "finding" => "F1", "fixed" => false, "reason" => "残る" }])
      run = run_review("--previous", previous, "--save-result", world.path("result.json"), files: "app/a.rb")
      expect(run.exit_code).to eq 1
      expect(run.stdout).to include("前の指摘")
      expect(saved["decisions"]).to eq([{ "finding" => "F1", "required" => true, "reason" => "not fixed since the previous round: 残る" }])
    end
  end

  requirement "review は、--previous を使用法に出し、読めない前の回の記録では終了コード2で終わる" do
    it "出して終わる" do
      help = world.run([ROUND_REVIEW, "--help"])
      expect(help.exit_code).to eq 0
      expect(help.stdout).to include("--previous", "previous round")
      missing = run_review("--previous", world.path("none.json"))
      expect([missing.exit_code, missing.stdout, missing.stderr.empty?]).to eq([2, "", false])
      world.write("bad.json", JSON.generate("plan" => ROUND_PLAN, "findings" => [], "decisions" => []))
      broken = run_review("--previous", world.path("bad.json"), files: "app/a.rb")
      expect([broken.exit_code, broken.stdout]).to eq([2, ""])
    end
  end
end
