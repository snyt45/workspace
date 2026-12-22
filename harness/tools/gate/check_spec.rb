%w[digest fileutils json open3 shellwords stringio tmpdir].each { require it }
require_relative "../../test/spec_helper"
require_relative "../lib/plan"
require_relative "state"
require_relative "records"
require_relative "repo"
require_relative "screen"
require_relative "check_table"
require_relative "check"
RSpec.part do
  let(:dir) { Dir.mktmpdir }
  let(:home) { Dir.mktmpdir }
  let(:io) { StringIO.new }
  let(:repo) { Gate::Repo.new(dir) }
  let(:state) { Gate::State.new(File.join(dir, ".git/gate.json")) }
  let(:plan) { File.join(home, "plan.yml") }
  let(:records) { Gate::Records.new(File.join(dir, ".git/gate/log.jsonl")) }
  let(:text) { "title: 題\npurpose: 目的\nscope:\n  - a/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n" }
  before do
    File.write(plan, text)
    FileUtils.mkdir_p(File.join(dir, "a"))
    File.write(File.join(dir, "a/x"), "1\n")
    system("git init -q && git add a && git -c user.name=t -c user.email=t@t commit -q -m first", chdir: dir)
  end
  def run_check(review: nil, dotgate: nil, carried: {}, spec_changes: nil, base: repo.head, attempts: [], without_approved_comments: false, common: "", approve_comments: false)
    state.create(plan: { "file" => plan, "text" => text }, base:, carried:)
    attempts.each { state.add_attempt(it) }
    File.write(state_file, JSON.generate(JSON.parse(File.read(state_file)).reject { |key, _| key == "approved_comments" })) if without_approved_comments
    stub_const("Gate::Check::REVIEW", review) if review
    stub_const("Gate::Check::SPEC_CHANGES", spec_changes) if spec_changes
    @check = Gate::Check.new(state:, repo:, records:, screen: Gate::Screen.new(io), table: Gate::CheckTable.new(common:, dotgate:, harness: home), failures: 0, limit: 3, approve_comments:)
    [begin; @check.call; :passed; rescue Gate::Failed; :failed; end, @check.attempt]
  end
  def state_file = File.join(dir, ".git/gate.json")
  def script(name, code, text = "x") = File.join(home, name).tap { File.write(it, "#!/bin/sh\necho '#{text}'\n#{code}\n"); File.chmod(0o755, it) }
  def fake_review(code, text, result: { "findings" => [], "decisions" => [] })
    n = @reviews = (@reviews || 0) + 1
    data = File.join(home, "result-#{n}.json")
    File.write(data, JSON.generate(result))
    File.join(home, "review-#{n}").tap do |path|
      File.write(path, <<~SH)
        #!/bin/sh
        [ #{code} = 2 ] && { echo broken >&2; exit 2; }
        printf '%s\\n' "$@" > #{File.join(home, "args-#{n}")}
        while [ $# -gt 0 ]; do
          [ "$1" = "--save-result" ] && cp #{data} "$2"
          [ "$1" = "--previous" ] && cp "$2" #{File.join(home, "previous-#{n}.json")}
          shift
        done
        echo '#{text}'
        exit #{code}
      SH
      File.chmod(0o755, path)
    end
  end
  def review_args(n = @reviews) = File.readlines(File.join(home, "args-#{n}"), chomp: true)
  requirement "review より前の段で止まるとき、gate は、review を呼ばず、数えない" do
    it "止める" do
      results = []
      File.write(File.join(dir, "unexpected.txt"), "x\n")
      results << run_check(review: fake_review(0, "ok"))
      state.delete
      File.delete(File.join(dir, "unexpected.txt"))
      results << run_check(review: fake_review(0, "ok"))
      state.delete
      File.write(File.join(dir, "a/x"), "2\n")
      results << run_check(dotgate: "@review x\n", review: fake_review(0, "ok"))
      state.delete
      results << run_check(dotgate: "** false\n", review: fake_review(0, "ok"))
      state.delete
      results << run_check(spec_changes: script("sc", "echo broken >&2\nexit 1"), review: fake_review(0, "ok"))
      expect(results.map { |r, a| [r, a["reviewed"]] }).to eq [[:failed, false]] * 5
      expect(io.string).to include("unexpected.txt", "broken")
    end
    it "コメント検査の道具が失敗したら、承認済みの指定でも止める" do
      File.write(File.join(dir, "a/x"), "2\n")
      FileUtils.mkdir_p(File.join(home, "tools/review"))
      File.write(File.join(home, "tools/review/check-comments"), "#!/bin/sh\necho 'broken tool' >&2\nexit 1\n")
      File.chmod(0o755, File.join(home, "tools/review/check-comments"))
      result, attempt = run_check(review: fake_review(0, "ok"), common: "** tools/review/check-comments\n", approve_comments: true)
      expect([result, attempt["reviewed"]]).to eq [:failed, false]
      expect(io.string).to include("broken tool")
    end
  end
  requirement "計画の範囲か設計が変わると、gate は、plan の段で知らせ、新しい範囲で通す" do
    it "知らせて通す" do
      File.write(File.join(dir, "a/x"), "2\n")
      expect(run_check(review: fake_review(0, "ok")).first).to eq :passed
      baseline = io.string.lines.size
      io.truncate(0)
      io.rewind
      state.delete
      File.write(plan, text.sub("a/**", "a/**\n  - b/**").sub("設計", "設計2"))
      FileUtils.mkdir_p(File.join(dir, "b"))
      File.write(File.join(dir, "b/y"), "1\n")
      expect(run_check(review: fake_review(0, "ok")).first).to eq :passed
      expect(io.string.lines.size).to eq baseline + 2
    end
  end
  requirement "計画の題か目的か仕様が変わったか計画が読めないと、gate は、plan の段で止める" do
    it "止める" do
      File.write(File.join(dir, "a/x"), "2\n")
      File.write(plan, text.sub("題", "別の題"))
      expect(run_check(review: fake_review(0, "ok")).first).to eq :failed
      state.delete
      File.delete(plan)
      expect(run_check(review: fake_review(0, "ok")).first).to eq :failed
      expect(io.string).to include(plan)
      state.delete
      File.write(plan, "title: [")
      expect(run_check(review: fake_review(0, "ok")).first).to eq :failed
    end
  end
  requirement "review の回の記録と終了コードと、前の回の確認を、gate は扱う" do
    it "分ける" do
      File.write(File.join(dir, "a/x"), "2\n")
      expect(run_check(review: fake_review(0, "ok")).then { |r, a| [r, a["failed"]] }).to eq [:passed, false]
      state.delete
      expect(run_check(review: fake_review(1, "bad")).then { |r, a| [r, a["reviewed"], a["failed"]] }).to eq [:failed, true, true]
      state.delete
      expect(run_check(review: fake_review(2, "x")).then { |r, a| [r, a["reviewed"], a["failed"]] }).to eq [:failed, true, false]
      expect(io.string).to include("ok", "bad", "broken")
    end
    it "承認済みのコメントのキーが無い状態でも通す" do
      File.write(File.join(dir, "a/x"), "2\n")
      expect(run_check(review: fake_review(0, "ok"), without_approved_comments: true).first).to eq :passed
    end
    it "記録する" do
      File.write(File.join(dir, "a/x"), "2\n")
      result = { "findings" => [{ "id" => "F1", "by" => "first", "file" => "a/x", "line" => 1, "text" => "t" }], "decisions" => [{ "finding" => "F1", "required" => false, "reason" => "r" }] }
      base = repo.head
      passed, attempt = run_check(review: fake_review(0, "ok", result:))
      expect(passed).to eq :passed
      expect(attempt.slice("plan", "findings", "decisions")).to eq("plan" => text, "findings" => result["findings"], "decisions" => result["decisions"])
      expect(attempt.keys).not_to include("checks", "review_command")
      expect(repo.git("show", "#{attempt['tree']}:a/x")).to eq "2\n"
      expect([repo.git("diff", "--cached", "--name-only"), repo.head]).to eq ["", base]
    end
    it "前の回を渡し、tree の無い回は渡さない" do
      File.write(File.join(dir, "a/x"), "2\n")
      found = { "findings" => [{ "id" => "F1", "by" => "first", "file" => "a/x", "line" => 1, "text" => "前の指摘" }], "decisions" => [{ "finding" => "F1", "required" => true, "reason" => "r" }] }
      _, attempt = run_check(review: fake_review(1, "bad", result: found))
      run_check(review: fake_review(0, "ok"), attempts: [attempt])
      expect(review_args.grep(/--previous/)).not_to be_empty
      previous = JSON.parse(File.read(File.join(home, "previous-#{@reviews}.json")))
      expect(previous.slice("plan", "tree", "findings", "decisions")).to eq(attempt.slice("plan", "tree", "findings", "decisions"))

      records.add(outcome: "abort", commit: nil, plan: text, plan_file: plan, base: repo.head, files: ["a/x"], attempts: [attempt])
      run_check(review: fake_review(0, "ok"))
      expect(review_args.grep(/--previous/)).not_to be_empty
      expect(JSON.parse(File.read(File.join(home, "previous-#{@reviews}.json")))["tree"]).to eq attempt["tree"]

      file = File.join(dir, ".git/gate/log.jsonl")
      File.write(file, JSON.generate("outcome" => "ok", "commit" => "abc1234", "plan" => text, "plan_file" => plan, "base" => repo.head, "files" => ["a/x"], "attempts" => [{ "screen" => "old\n", "reviewed" => true, "failed" => false, "findings" => [], "decisions" => [] }]) + "\n")
      run_check(review: fake_review(0, "ok"))
      expect(review_args.grep(/--previous/)).to be_empty
    end
    it "1件1行で出す" do
      File.write(File.join(dir, "a/x"), "2\n")
      found = { "findings" => [{ "id" => "F1", "file" => "a/x", "line" => 1, "text" => "甲" }], "decisions" => [{ "finding" => "F1", "required" => true, "reason" => "r" }] }
      _, attempt = run_check(review: fake_review(0, "ok", result: found))
      previous = [{ "finding" => "F1", "file" => "a/x", "line" => 1, "text" => "甲", "fixed" => true, "reason" => "直した" }, { "finding" => "F2", "file" => "a/x", "line" => 1, "text" => "乙", "fixed" => false, "reason" => "残る" }]
      result = { "findings" => [], "decisions" => [], "previous" => previous }
      run_check(review: fake_review(0, "ok", result:), attempts: [attempt])
      lines = io.string.lines(chomp: true).select { it.include?("previous finding") }
      expect(lines.size).to eq 2
      expect(lines.find { it.include?("甲") }).to include("fixed")
      expect(lines.find { it.include?("甲") }).not_to include("not fixed")
      expect(lines.find { it.include?("乙") }).to include("not fixed", "残る")
    end
  end
  requirement "通った時、gate は、対象・計画・.gate のどれかが変わると変わる照合用の値を、状態に残す" do
    it "残す" do
      File.write(File.join(dir, "a/x"), "2\n")
      run_check(review: fake_review(0, "ok"))
      passed = state.passed
      expect(passed).to eq @check.fingerprint(["a/x"])
      File.write(File.join(dir, "a/x"), "3\n")
      expect(@check.fingerprint(["a/x"])).not_to eq passed
      File.write(File.join(dir, "a/x"), "2\n")
      File.write(plan, "#{text}\n")
      expect(@check.fingerprint(["a/x"])).not_to eq passed
      File.write(plan, text)
      state.delete
      run_check(review: fake_review(0, "ok"), dotgate: "** true\n")
      expect(state.passed).not_to eq passed
    end
  end
end
