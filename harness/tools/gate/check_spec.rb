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
  let(:text) { "title: 題\npurpose: 目的\nscope:\n  - a/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n" }
  before do
    File.write(plan, text)
    FileUtils.mkdir_p(File.join(dir, "a"))
    File.write(File.join(dir, "a/x"), "1\n")
    system("git init -q && git add a && git -c user.name=t -c user.email=t@t commit -q -m first", chdir: dir)
  end
  def run_check(review: nil, dotgate: nil, carried: {}, spec_changes: nil, base: repo.head, without_approved_comments: false, common: "", approve_comments: false)
    state.create(plan: { "file" => plan, "text" => text }, base:, carried:)
    File.write(state_file, JSON.generate(JSON.parse(File.read(state_file)).reject { |key, _| key == "approved_comments" })) if without_approved_comments
    stub_const("Gate::Check::REVIEW", review) if review
    stub_const("Gate::Check::SPEC_CHANGES", spec_changes) if spec_changes
    @check = Gate::Check.new(state:, repo:, screen: Gate::Screen.new(io), table: Gate::CheckTable.new(common:, dotgate:, harness: home), failures: 0, limit: 3, approve_comments:)
    [begin; @check.call; :passed; rescue Gate::Failed; :failed; end, @check.attempt]
  end
  def state_file = File.join(dir, ".git/gate.json")
  def script(name, code, text = "x") = File.join(home, name).tap { File.write(it, "#!/bin/sh\necho '#{text}'\n#{code}\n"); File.chmod(0o755, it) }
  def fake_review(code, text) = script("review-#{code}", "[ #{code} = 2 ] && echo broken >&2\nexit #{code}", text)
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
  requirement "範囲の中だけを変えた時、gate は、review の終了コードで、合格・不合格（数える）・実行できない（数えない）を分ける" do
    it "分ける" do
      File.write(File.join(dir, "a/x"), "2\n")
      expect(run_check(review: fake_review(0, "ok")).then { |r, a| [r, a["failed"], a["review_command"]] }).to eq [:passed, false, File.join(home, "review-0")]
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
