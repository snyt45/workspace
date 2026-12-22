require_relative "../../test/spec_helper"
require "digest"
require "fileutils"
require "json"
require "time"
require_relative "../lib/plan"
require_relative "state"
require_relative "records"
RSpec.part do
  plan = ->(spec) { "title: 題\npurpose: 目的\nscope:\n  - a/**\nspec:\n  - #{spec}\ndesign:\n  - 設計\n" }
  let(:file) { File.join(Dir.mktmpdir, "log.jsonl") }
  let(:records) { Gate::Records.new(file) }
  let(:old) { JSON.generate("outcome" => "ok", "commit" => "abc1234def", "plan" => plan.("甲"), "failures" => 5, "screens" => ["one\n", "two\n"]) }
  requirement "同じ計画の記録があるとき、gate は、不合格を数え、前の回を探し、前の形の記録は0として読む" do
    it "数える" do
      records.add(outcome: "abort", commit: nil, plan: plan.("甲"), files: [], attempts: [{ "failed" => true }, { "failed" => false }])
      records.add(outcome: "abort", commit: nil, plan: plan.("乙"), files: [], attempts: [{ "failed" => true }])
      File.open(file, "a") { it.puts old }
      expect([records.failures(plan.("甲")), records.failures(plan.("丙"))]).to eq [1, 0]
    end
    it "前の回を探す" do
      treed = { "tree" => "t1", "findings" => [], "decisions" => [] }
      bare = { "findings" => [], "decisions" => [] }
      records.add(outcome: "abort", commit: nil, plan: plan.("甲"), plan_file: "p.yml", base: "b1", files: [], attempts: [treed])
      expect(records.previous_round(file: "p.yml", base: "b1", attempts: [bare, treed])).to eq treed
      expect(records.previous_round(file: "p.yml", base: "b1", attempts: [bare])).to eq treed
      records.add(outcome: "abort", commit: nil, plan: plan.("甲"), plan_file: "p.yml", base: "b1", files: [], attempts: [bare, treed.merge("tree" => "t2")])
      expect(records.previous_round(file: "p.yml", base: "b1", attempts: [])["tree"]).to eq "t2"
      expect(records.previous_round(file: "q.yml", base: "b1", attempts: [])).to be_nil
      expect(records.previous_round(file: "p.yml", base: "b2", attempts: [])).to be_nil
    end
  end
  requirement "記録の一覧を出すとき、gate は、新しい順に枝や作業場所と一緒に出し、同時の追記と書けない時を扱う" do
    it "出す" do
      File.write(file, old + "\n")
      records.add(outcome: "abort", commit: nil, plan: plan.("乙"), files: [], attempts: [{ "screen" => "x\n" }])
      records.add(outcome: "ok", commit: "def5678", plan: plan.("丙"), files: [], attempts: [], branch: "side", worktree: "/places/side")
      rows = records.rows
      expect(rows.size).to eq 3
      expect(rows.first).to include("題", "side")
      expect(rows.first).not_to include("abc1234")
      expect(rows.last).to include("abc1234", "題")
      expect(rows.last).not_to include("side", "nil")
      expect { Gate::Records.new(File.join(file, "log.jsonl")).add(outcome: "ok", commit: "c", plan: "", files: [], attempts: []) }.to output(/log\.jsonl/).to_stderr
    end
    it "行が混ざらない" do
      records
      pids = 4.times.map do
        fork do
          10.times { records.add(outcome: "abort", commit: nil, plan: plan.("甲"), files: [], attempts: [{ "failed" => false, "screen" => "x" * 2000 }]) }
          exit!(0)
        end
      end
      pids.each { Process.wait(it) }
      lines = File.readlines(file, chomp: true)
      expect(lines.size).to eq 40
      expect(lines.map { JSON.parse(it)["attempts"].size }).to all(eq 1)
    end
  end
  requirement "コミットを渡すと、gate は、記録の画面を回の順に返し、前の形の記録は screens を1回ずつ読む" do
    it "返す" do
      File.write(file, old + "\n")
      records.add(outcome: "abort", commit: "def5678abc", plan: plan.("乙"), files: [], attempts: [{ "screen" => "x\n" }])
      expect([records.screens("abc1234"), records.screens("def5678")]).to eq ["one\ntwo\n", "x\n"]
      expect { records.screens("none") }.to raise_error(Gate::Failed)
    end
  end
end
