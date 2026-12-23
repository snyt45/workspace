require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "../gate/dotgate"

RSpec.part do
  SAMPLES = File.join(Sandbox::DOTFILES, "harness/tools/review/samples")
  MEASURE_BIN = File.join(SAMPLES, "measure")
  MEASURE_PROMPTS = File.join(Sandbox::DOTFILES, "harness/tools/review/prompts")
  MATCH = File.join(SAMPLES, "match.md")
  MEASURE_ROLES = %w[first adversarial confirm plan].to_h { |role| [File.readlines(File.join(MEASURE_PROMPTS, "#{role}.md"), chomp: true).first, role] }
                   .merge(File.readlines(MATCH, chomp: true).first => "match")
  MEASURE_PLAN = "title: 題\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 空が弾かれる\ndesign:\n  - 既存に足す\n"
  ANSWERS = "A1\tapp/a.rb:1\t入力が空でも通る\t直すべき\t壊れる\nA2\tapp/a.rb:1\t名前\t直さなくてよい\t好み\nA3\tapp/a.rb:2\t上限が無い\t直すべき\t壊れる\nA4\tapp/a.rb:1\t変数名\t直すべき\t読みにくい\nA5\tapp/a.rb:1\t例外\t迷う\t好み\n"
  let(:world) { Sandbox.new }
  let(:repo) { world.git_repository("repo") }
  after { world.cleanup }
  let(:env) do
    { "REVIEW_AI" => world.path("bin/fake-claude"), "MEASURE_AI" => world.path("bin/fake-claude"),
      "REVIEW_AI_TIMEOUT_SECONDS" => "30", "MEASURE_AI_TIMEOUT_SECONDS" => "30", "GATE_FILES" => nil }
  end
  before do
    world.write("plan.yml", MEASURE_PLAN)
    world.write("repo/app/a.rb", "x = 1\n")
    world.git(repo, "add", "app/a.rb")
    world.git(repo, "commit", "-q", "-m", "first")
    world.fake_claude("fake-claude", roles: MEASURE_ROLES)
    answer("first", findings: [])
    answer("adversarial", findings: [])
    answer("confirm", decisions: [])
    answer("plan", findings: [])
    answer("match", matches: [])
  end
  def answer(role, data) = world.write("ai/#{role}.json", JSON.generate(data))
  def measure_args
    [MEASURE_BIN, "--folder", ".", "--plan", world.path("plan.yml"), "--answers", world.path("answers.tsv"), "--name", "demo"]
  end

  requirement "review は、measure で、見本を空のフォルダに git のリポジトリとして広げ、見本が無いか空でない先なら失敗する" do
    it "広げ、見本が無いか空でない先なら断る" do
      out = world.path("out")
      ok = world.run([MEASURE_BIN, "--expand", "loans-fee", out])
      expect(ok.exit_code).to eq 0
      expect(File.exist?(File.join(out, "plan.yml"))).to be true
      expect(File.exist?(File.join(out, "answers.tsv"))).to be false
      expect(world.git(out, "rev-list", "--count", "HEAD")).to eq "1"
      expect(world.git(out, "status", "--short")).to include("M lib/loan.rb", "M test/loan_test.rb")
      missing = world.run([MEASURE_BIN, "--expand", "no-such-sample", world.path("other")])
      world.write("full/x", "x")
      full = world.run([MEASURE_BIN, "--expand", "loans-fee", world.path("full")])
      expect([missing, full].map { |r| [r.exit_code, r.stderr.empty?] }).to eq([[1, false], [1, false]])
    end
  end

  requirement "review は、measure を引数なしで流すと、見本ごとに1行を出し、--out に review と結び付けの JSON を残す" do
    it "見本ごとの JSON を残す" do
      out = world.path("kept")
      run = world.run([MEASURE_BIN, "--out", out], env:, chdir: world.root)
      names = Dir[File.join(SAMPLES, "*", "change.diff")].map { File.basename(File.dirname(it)) }.sort
      expect(run.exit_code).to eq 0
      expect(run.stdout.lines.map { it.split.first }.select { names.include?(it) }.sort).to eq(names)
      expect(Dir[File.join(out, "*.match.json")].map { File.basename(it, ".match.json") }.sort).to eq(names)
      expect(Dir[File.join(out, "*.review.json")].size).to eq(names.size)
    end
  end

  requirement "review は、measure で、指摘を正解の行に結んで当たり・外れ・保留・見逃しを数え、--recount で同じ数を出す" do
    it "数え直す" do
      texts = %w[空が通る 空の入力で壊れる 名前が曖昧 ログが無い 変数が短い 例外の扱い]
      answer("first", findings: texts.map { { file: "app/a.rb", line: 1, text: it } })
      answer("confirm", decisions: %w[F1 F2 F3 F4 F6].map { { "finding" => it, "scene" => "s", "trace" => [{ "file" => "app/a.rb", "line" => 1, "quote" => "x = 2" }], "reason" => "r", "required" => true } } +
        [{ "finding" => "F5", "scene" => "", "trace" => [], "reason" => "r", "required" => false }])
      answer("match", matches: [%w[F1 A1], %w[F2 A1], %w[F3 A2], ["F4", nil], %w[F5 A4], %w[F6 A5]].map { { "finding" => it[0], "row" => it[1] } })
      world.write("answers.tsv", ANSWERS)
      world.write("repo/app/a.rb", "x = 2\n")
      kept = world.path("kept")
      run = world.run(measure_args + ["--out", kept], env:, chdir: repo)
      recounted = world.run([MEASURE_BIN, "--recount", kept], env:, chdir: world.root)
      line = run.stdout.lines.find { it.start_with?("demo") }
      expect(run.exit_code).to eq 0
      expect(line.split.drop(2).join(" ").scan(/\d+/)).to eq %w[5 1 1 1 1 3 1 1 1]
      expect(run.stdout).to include("ログが無い")
      expect(recounted.exit_code).to eq 0
      expect(recounted.stdout).to eq run.stdout
    end
  end

  requirement "review は、measure に --allow で数を渡されると、全部の見本の見逃しの合計か誤りの合計が渡された数を超えた時に終了コード1で終わる" do
    def keep_sample(folder, name, kind, required)
      finding = { id: "F1", file: "app/a.rb", line: 1, text: "指摘", required: }
      world.write("#{folder}/#{name}.match.json", JSON.generate(name:, seconds: 1.0, rows: [{ id: "A1", kind: }], findings: [finding], matches: { "F1" => "A1" }))
    end

    def exit_code(kept, *allow) = world.run([MEASURE_BIN, "--recount", world.path(kept), *allow], chdir: world.root).exit_code

    it "必須で見つからない直すべき行と、必須にした直さなくてよい行を、見本をまたいで別々に数える" do
      { "missed" => ["直すべき", false], "wrong" => ["直さなくてよい", true] }.each do |folder, (kind, required)|
        %w[one two].each { |name| keep_sample(folder, name, kind, required) }
        keep_sample("mixed", folder, kind, required)
      end
      expect(%w[missed wrong].map { |kept| [exit_code(kept, "--allow", "1"), exit_code(kept, "--allow", "2"), exit_code(kept)] }).to eq [[1, 0, 0]] * 2
      expect(exit_code("mixed", "--allow", "1")).to eq 0
    end
  end

  requirement "review は、measure を、受け入れ基準かレビューの指示文が変わった gate check から当てられる" do
    it "差分の指示文と基準は差分の見本、計画の指示文は計画の見本、共通の prompts.rb は両方に当たる" do
      dotgate = Gate::Dotgate.new(Sandbox::DOTFILES)
      changes = "harness/tools/review/samples/measure --allow 1"
      plans = "harness/tools/review/samples/measure --plans --allow 0"
      expected = { "harness/acceptance-criteria.yml" => [changes], "harness/tools/review/prompts.rb" => [changes, plans],
                   **%w[first adversarial confirm].to_h { ["harness/tools/review/prompts/#{it}.md", [changes]] }, "harness/tools/review/prompts/plan.md" => [plans] }
      expect(expected.keys).to all(satisfy { File.file?(File.join(Sandbox::DOTFILES, it)) })
      expect(expected.keys.to_h { |path| [path, dotgate.checks([path]).grep(/measure/)] }).to eq expected
    end
  end

  requirement "review は、measure で、計画の見本の全部に計画のレビューを掛け、見本ごとに1行出す" do
    it "全部の計画に見本の行を出す" do
      run = world.run([MEASURE_BIN, "--plans"], env:, chdir: world.root)
      names = Dir[File.join(SAMPLES, "plans", "*", "plan.yml")].map { File.basename(File.dirname(it)) }.sort
      lines = run.stdout.lines.map(&:strip)
      expect(run.exit_code).to eq 0
      expect(lines.count { |line| names.any? { |name| line.start_with?("#{name} ") } }).to eq(names.size)
      expect(run.stderr).to eq ""
    end
  end

  requirement "review は、measure で、結び付けの AI が失敗するか正解の一覧の形が崩れていると、見本を失敗と出して終了コード1で終わる" do
    it "失敗した見本を標準エラーに出し、5列でない行と知らない分け方の行を断る" do
      answer("first", findings: [{ file: "app/a.rb", line: 1, text: "空が通る" }])
      answer("confirm", decisions: [{ finding: "F1", scene: "s", trace: [{ file: "app/a.rb", line: 1, quote: "x = 1" }], reason: "r", required: true }])
      world.write("ai/match.fail", "boom")
      world.write("answers.tsv", "A1\tapp/a.rb:1\t入力が空でも通る\t直すべき\t壊れる\n")
      world.write("repo/app/a.rb", "x = 2\n")
      failed = world.run(measure_args, env:, chdir: repo)
      File.delete(world.path("ai/match.fail"))
      world.write("answers.tsv", "A1\ta\tb\t直すべき\n")
      short = world.run(measure_args, env:, chdir: repo)
      world.write("answers.tsv", "A1\ta\tb\t好み\tc\n")
      unknown = world.run(measure_args, env:, chdir: repo)
      expect([failed, short, unknown].map { |r| [r.exit_code, r.stderr.include?("demo")] }).to eq([[1, true]] * 3)
    end
  end

  requirement "review は、measure で --base と --files を渡すと、比べる先と並べたファイルの差分だけを AI に渡す" do
    it "比べる先のコミットから並べたファイルの差分だけを指示文に載せる" do
      world.write("repo/app/b.rb", "y = 1\n")
      world.git(repo, "add", "app/b.rb")
      world.git(repo, "commit", "-q", "-m", "b")
      world.write("repo/app/a.rb", "x = 2\n")
      world.write("repo/app/b.rb", "y = 2\n")
      world.git(repo, "commit", "-qam", "second")
      world.write("files.txt", "app/b.rb\n")
      world.write("answers.tsv", "")
      run = world.run(measure_args + ["--base", "HEAD~1", "--files", world.path("files.txt")], env:, chdir: repo)
      prompt = world.read("ai/first.prompt")
      expect(run.exit_code).to eq 0
      expect(prompt).to include("app/b.rb", "y = 2")
      expect(prompt).not_to include("app/a.rb", "x = 2")
    end
  end
end
