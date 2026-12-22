require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "../lib/plan"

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

  requirement "review は、measure で、見本を空のフォルダに広げて変更前をコミットしたリポジトリにし、名前が無いか空でない先なら失敗する" do
    it "変更を作業フォルダに置き、正解の一覧は置かず、名前が無いか空でない先なら終了コード1で断る" do
      out = world.path("out")
      ok = world.run([MEASURE_BIN, "--expand", "loans-fee", out])

      expect(ok.exit_code).to eq 0
      expect(File.exist?(File.join(out, "plan.yml"))).to be true
      expect(File.exist?(File.join(out, "answers.tsv"))).to be false
      expect(world.git(out, "log", "--format=%s")).to eq "initial"
      expect(world.git(out, "status", "--short")).to include("M lib/loan.rb", "M test/loan_test.rb")

      missing = world.run([MEASURE_BIN, "--expand", "no-such-sample", world.path("other")])
      expect([missing.exit_code, missing.stderr.empty?]).to eq([1, false])

      world.write("full/x", "x")
      full = world.run([MEASURE_BIN, "--expand", "loans-fee", world.path("full")])
      expect([full.exit_code, full.stderr.empty?]).to eq([1, false])
    end
  end

  requirement "review は、measure の見本の計画を全部 plan.yml の正しい計画の形で持ち、plan.md を残さない" do
    it "正解の一覧がある見本の横に正しい plan.yml があり、plan.md が無い" do
      dirs = Dir[File.join(SAMPLES, "**", "answers.tsv")].map { File.dirname(it) }.sort
      expect(dirs).not_to be_empty
      bad = dirs.reject { |dir| File.file?(File.join(dir, "plan.yml")) && Plan.read(File.read(File.join(dir, "plan.yml"), encoding: "UTF-8")).valid? }

      expect(bad).to eq []
      expect(Dir[File.join(SAMPLES, "**", "plan.md")]).to eq []
    end
  end

  requirement "review は、measure を引数なしで流すと、見本ごとに1行を出し、--out に review と結び付けの JSON を残す" do
    it "9つの見本を数え、見本ごとの JSON を2つずつ書く" do
      out = world.path("kept")
      run = world.run([MEASURE_BIN, "--out", out], env:, chdir: world.root)
      names = Dir[File.join(SAMPLES, "*", "change.diff")].map { File.basename(File.dirname(it)) }.sort

      expect(run.exit_code).to eq 0
      expect(names.size).to eq 9
      expect(run.stdout.lines.grep(/^loans-/).map { it.split.first }.sort).to eq(names)
      expect(Dir[File.join(out, "*.match.json")].map { File.basename(it, ".match.json") }.sort).to eq(names)
      expect(Dir[File.join(out, "*.review.json")].size).to eq(9)
    end
  end

  requirement "review は、measure で、指摘を正解の行に結んで当たり・外れ・保留・見逃しを数え、--recount で同じ数を出す" do
    it "同じ行の複数の指摘を1と数え、迷う行を保留にし、保存した JSON から数え直す" do
      texts = %w[空が通る 空の入力で壊れる 名前が曖昧 ログが無い 変数が短い 例外の扱い]
      answer("first", findings: texts.map { { file: "app/a.rb", line: 1, text: it } })
      answer("confirm", decisions: %w[F1 F2 F3 F4 F6].map { { "finding" => it, "scene" => "s", "trace" => [{ "file" => "app/a.rb", "line" => 1, "quote" => "x = 1" }], "reason" => "r", "required" => true } } +
        [{ "finding" => "F5", "scene" => "", "trace" => [], "reason" => "r", "required" => false }])
      answer("match", matches: [%w[F1 A1], %w[F2 A1], %w[F3 A2], ["F4", nil], %w[F5 A4], %w[F6 A5]].map { { "finding" => it[0], "row" => it[1] } })
      world.write("answers.tsv", ANSWERS)
      world.write("repo/app/a.rb", "x = 2\n")
      kept = world.path("kept")

      run = world.run(measure_args + ["--out", kept], env:, chdir: repo)
      recounted = world.run([MEASURE_BIN, "--recount", kept], env:, chdir: world.root)

      expect(run.exit_code).to eq 0
      expect(run.stdout).to include("required 5 (hit 1, miss 1, hold 1, unlisted 1)", "fix 3 (required 1, optional 1, missed 1)", "miss 1/2 (50%)", "missed 2/3 (67%)", "ログが無い")
      expect(recounted.exit_code).to eq 0
      expect(recounted.stdout).to include("required 5 (hit 1, miss 1, hold 1, unlisted 1)", "fix 3 (required 1, optional 1, missed 1)")
    end
  end

  requirement "review は、measure で、計画の見本の全部に計画のレビューを掛けて同じ形の1行を出す" do
    it "9つの計画の見本を review-plan に掛け、それぞれの行を出す" do
      run = world.run([MEASURE_BIN, "--plans"], env:, chdir: world.root)
      names = Dir[File.join(SAMPLES, "plans", "*", "plan.yml")].map { File.basename(File.dirname(it)) }.sort
      rows = run.stdout.lines.select { it.match?(/\A[a-z-]+  /) && !it.start_with?("total") }.map { it.split.first }.sort

      expect(run.exit_code).to eq 0
      expect(names.size).to eq 9
      expect(rows).to eq(names)
      expect(run.stdout).to include("required 0 (hit 0, miss 0, hold 0, unlisted 0)")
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
      expect(failed.exit_code).to eq 1
      expect(failed.stderr).to include("demo")

      File.delete(world.path("ai/match.fail"))
      world.write("answers.tsv", "A1\ta\tb\t直すべき\n")
      short = world.run(measure_args, env:, chdir: repo)
      expect([short.exit_code, short.stderr.include?("demo")]).to eq([1, true])

      world.write("answers.tsv", "A1\ta\tb\t好み\tc\n")
      unknown = world.run(measure_args, env:, chdir: repo)
      expect([unknown.exit_code, unknown.stderr.include?("demo")]).to eq([1, true])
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

      expect(run.exit_code).to eq 0
      expect(world.read("ai/first.prompt").scan(/^diff --git/).size).to eq 1
      expect(world.read("ai/first.prompt")).to include("app/b.rb")
      expect(world.read("ai/first.prompt")).not_to include("app/a.rb")
    end
  end
end
