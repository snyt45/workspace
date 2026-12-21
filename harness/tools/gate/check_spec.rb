require "digest"
require "fileutils"
require "json"
require "open3"
require "shellwords"
require "stringio"
require "tmpdir"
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

  def run_check(review: nil, dotgate: nil, carried: {}, spec_changes: nil, base: repo.head)
    state.create(plan: { "file" => plan, "text" => text }, base:, carried:)
    stub_const("Gate::Check::REVIEW", review) if review
    stub_const("Gate::Check::SPEC_CHANGES", spec_changes) if spec_changes
    check = Gate::Check.new(state:, repo:, screen: Gate::Screen.new(io), table: Gate::CheckTable.new(common: "", dotgate:, harness: dir), failures: 0, limit: 3)
    result = begin
      check.call
      :passed
    rescue Gate::Failed
      :failed
    end
    @check = check
    [result, check.attempt]
  end

  def script(name, code, text = "x")
    File.join(home, name).tap { File.write(it, "#!/bin/sh\necho '#{text}'\n#{code}\n"); File.chmod(0o755, it) }
  end

  def fake_review(code, text) = script("review-#{code}", "[ #{code} = 2 ] && echo broken >&2\nexit #{code}", text)

  requirement "files の段で止まる時、gate は、理由を出し、review を呼ばず、数えない" do
    it "止める" do
      File.write(File.join(dir, "b"), "x\n")
      expect(run_check.first).to eq :failed
      expect(io.string).to include("files    ✗ outside scope: b", "ask the lead to add it to scope in the plan", "not counted")
    end

    it "変更が無い・HEAD が動いた・持ち込みに触れた時も止める" do
      expect(run_check.then { |r, a| [r, a["reviewed"]] }).to eq [:failed, false]
      expect(io.string).to include("files    ✗ no changes")
      state.delete
      old = repo.head
      system("git -c user.name=t -c user.email=t@t commit -q --allow-empty -m moved", chdir: dir)
      run_check(base: old)
      expect(io.string).to include("files    ✗ HEAD moved (start #{old[0, 7]}")
      state.delete
      File.write(File.join(dir, "a/x"), "2\n")
      run_check(carried: { "a/x" => "other" }, review: fake_review(0, "ok"))
      expect(io.string).to include("✗ touched carried-in files: a/x")
    end
  end

  requirement "plan の段で止まる時、gate は、題が変わった計画と、消えた計画と、古い @review の行を断る" do
    it "断る" do
      File.write(File.join(dir, "a/x"), "2\n")
      File.write(plan, text.sub("a/**", "a/**\n  - b/**"))
      run_check(review: fake_review(0, "ok"))
      state.delete
      File.write(plan, text.sub("題", "別の題"))
      expect(run_check.first).to eq :failed
      File.delete(plan)
      state.delete
      run_check
      expect(io.string).to include("· scope changed", "✗ title, purpose or spec changed since start", "✗ plan file is gone")
    end

    it "古い @review の行は checks の段で止める" do
      File.write(File.join(dir, "a/x"), "2\n")
      expect(run_check(dotgate: "@review x\n").first).to eq :failed
      expect(io.string).to include("checks   ✗ .gate has an old @review line")
    end
  end

  requirement "検査と spec_changes が失敗した時、gate は、review を呼ばず、数えない" do
    it "呼ばない" do
      File.write(File.join(dir, "a/x"), "2\n")
      expect(run_check(dotgate: "** false\n", review: fake_review(0, "ok")).then { |r, a| [r, a["reviewed"]] }).to eq [:failed, false]
      state.delete
      run_check(spec_changes: script("sc", "echo broken >&2\nexit 1"))
      expect(io.string).to include("checks   ✗ false", "files    ✗ spec_changes failed: broken")
    end
  end

  requirement "範囲の中だけを変えた時、gate は、review の終了コードで、合格・不合格（数える）・実行できない（数えない）を分け、文を画面に出す" do
    it "分ける" do
      File.write(File.join(dir, "a/x"), "2\n")
      expect(run_check(review: fake_review(0, "ok")).then { |r, a| [r, a["failed"], a["review_command"]] }).to eq [:passed, false, File.join(home, "review-0")]
      state.delete
      expect(run_check(review: fake_review(1, "bad")).then { |r, a| [r, a["reviewed"], a["failed"]] }).to eq [:failed, true, true]
      state.delete
      expect(run_check(review: fake_review(2, "x")).then { |r, a| [r, a["failed"]] }).to eq [:failed, false]
      expect(io.string).to include("review   ✓ ok", "✓ PASSED", "review   ✗ bad", "attempt 1 of 3", "review   ✗ review could not run: broken")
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
