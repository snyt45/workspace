require "fileutils"
require "json"
require "open3"
require "stringio"
require "tmpdir"
require_relative "../../test/spec_helper"
require_relative "cli"
require_relative "conversations"
require_relative "judge"
require_relative "support"
require_relative "records"
require_relative "report"

RSpec.part do
  TOOL = File.expand_path("harness-trend", __dir__)
  DAY = Time.new(2026, 12, 20, 12, 0, 0, "+09:00")
  PERIODS = [HarnessTrend::Period.parse("2026-12-20"), HarnessTrend::Period.parse("2026-12-21")].freeze

  def item_list(values, bucket = 0)
    values.map { |value| [value, bucket] }
  end

  def judge
    HarnessTrend::Judge.new
  end

  requirement "harness-trend は、前後の比が20%以上動き、幅が1をまたがなければ速さを良くなったと判定する" do
    it "前が100秒、後が80秒の30件ずつなら良くなった" do
      metric = judge.item_metric(item_list(Array.new(30) { 100.0 }), item_list(Array.new(30) { 80.0 }), aggregate: :median)
      expect(metric.verdict.status).to eq HarnessTrend::Judge::IMPROVED
      expect(metric.front).to eq 100.0
      expect(metric.back).to eq 80.0
    end
  end

  requirement "harness-trend は、前後の比が20%以上悪くなり、幅が1をまたがなければやり直しを悪くなったと判定する" do
    it "前が1回、後が1.2回の30件ずつなら悪くなった" do
      metric = judge.item_metric(item_list(Array.new(30) { 1.0 }), item_list(Array.new(30) { 1.2 }), aggregate: :mean)
      expect(metric.verdict.status).to eq HarnessTrend::Judge::WORSE
      expect(metric.front).to eq 1.0
      expect(metric.back).to be_within(1e-9).of(1.2)
    end
  end

  requirement "harness-trend は、件数が30件に届かない時はまだ言えないと出し、あと何件要るかを書く" do
    it "前が29件なら、まだ言えないと出して前があと1件と書く" do
      metric = judge.item_metric(item_list(Array.new(29) { 100.0 }), item_list(Array.new(30) { 50.0 }), aggregate: :median)
      expect(metric.verdict.status).to eq HarnessTrend::Judge::UNKNOWN
      expect(metric.verdict.note).to include("前があと1件")
    end
  end

  requirement "harness-trend は、両方に8件以上ある大きさが後の件数の80%に届かない時は大きさが違うと書く" do
    it "後の3つの大きさのうち1つだけが両方に8件以上なら、まだ言えないと出して大きさが違うと書く" do
      front = item_list(Array.new(30) { 100.0 }, 0)
      back = item_list(Array.new(10) { 50.0 }, 0) + item_list(Array.new(10) { 50.0 }, 1) + item_list(Array.new(10) { 50.0 }, 2)
      metric = judge.item_metric(front, back, aggregate: :median)
      expect(metric.verdict.status).to eq HarnessTrend::Judge::UNKNOWN
      expect(metric.verdict.note).to include("大きさが違う")
    end
  end

  requirement "harness-trend は、ok のあった日が7日に届かない時は聞いた回数をまだ言えないと出し、あと何日要るかを書く" do
    it "前が6日なら、まだ言えないと出して前があと1日と書く" do
      metric = judge.daily_metric(Array.new(6) { 1.0 }, Array.new(7) { 1.0 })
      expect(metric.verdict.status).to eq HarnessTrend::Judge::UNKNOWN
      expect(metric.verdict.note).to include("前があと1日")
    end
  end

  requirement "harness-trend は、質が5ポイント以上増えて幅が0をまたがなければ悪くなったと判定する" do
    it "前が直された0件、後が30件すべてなら悪くなったと判定する" do
      metric = judge.quality(Array.new(30) { false }, Array.new(30) { true })
      expect(metric.verdict.status).to eq HarnessTrend::Judge::WORSE
      expect(metric.front).to eq 0.0
      expect(metric.back).to eq 1.0
    end
  end

  requirement "harness-trend は、質の件数が足りないか悪くなった時は全体を良くなったと出さない" do
    it "質が悪くなったか件数不足なら全体は良くならず、件数が足りて差が小さいだけなら残りに良くなったがあれば良くなったとする" do
      statuses = { speed: HarnessTrend::Judge::IMPROVED, retry: HarnessTrend::Judge::UNKNOWN,
                   questions: HarnessTrend::Judge::UNKNOWN, cost: HarnessTrend::Judge::UNKNOWN,
                   quality: HarnessTrend::Judge::IMPROVED }
      verdict = HarnessTrend::Judge::Verdict
      expect(judge.overall(verdict.new(HarnessTrend::Judge::WORSE, nil, false), statuses.merge(quality: HarnessTrend::Judge::WORSE))).to be false
      expect(judge.overall(verdict.new(HarnessTrend::Judge::UNKNOWN, "件数が足りない（前があと30件）", true), statuses.merge(quality: HarnessTrend::Judge::UNKNOWN))).to be false
      expect(judge.overall(verdict.new(HarnessTrend::Judge::IMPROVED, nil, false), statuses)).to be true
      expect(judge.overall(verdict.new(HarnessTrend::Judge::UNKNOWN, "差が足りないか、幅がまたぐ", false), statuses.merge(quality: HarnessTrend::Judge::UNKNOWN))).to be true
    end
  end

  requirement "harness-trend は、会話の記録から、入力トークンを含むトークンと gate start の時刻を読む" do
    it "作業者の会話1本から、usage の4つの値を1回だけ足し、gate start のコマンドを取る" do
      dir = Dir.mktmpdir("harness-trend-spec")
      begin
        projects = File.join(dir, "projects")
        session_dir = File.join(projects, "-Users-x-toypo-api")
        FileUtils.mkdir_p(session_dir)
        file = File.join(session_dir, "s.jsonl")
        usage = { input_tokens: 1000, output_tokens: 100, cache_read_input_tokens: 200, cache_creation_input_tokens: 300 }
        lines = [
          { type: "user", timestamp: "2026-12-20T10:00:00+09:00", message: { content: "あなたは作業者です" } },
          { type: "assistant", timestamp: "2026-12-20T10:00:01+09:00", message: { id: "m1", usage: } },
          { type: "assistant", timestamp: "2026-12-20T10:00:02+09:00", message: { id: "m1", usage: } },
          { type: "assistant", timestamp: "2026-12-20T10:01:00+09:00", message: { content: [{ type: "tool_use", name: "Bash", input: { command: "gate start plan.yml" } }] } }
        ]
        File.write(file, lines.map { |line| JSON.generate(line) }.join("\n") + "\n")
        File.utime(Time.new(2026, 12, 20, 11, 0, 0, "+09:00"), Time.new(2026, 12, 20, 11, 0, 0, "+09:00"), file)
        result = HarnessTrend::Conversations.new(PERIODS, projects_dir: projects).call
        expect(result.tokens).to eq({ ["2026-12-20", "toypo-api"] => [1000, 100, 200, 300] })
        expect(result.gate_starts.map(&:last)).to include("gate start plan.yml")
        expect(result.errors).to eq []
      ensure
        FileUtils.rm_rf(dir)
      end
    end
  end

  requirement "harness-trend は、記録を読めない場合は読めなかった物の名前を出して0以外で終わる" do
    it "gate の記録が無ければ、そのパスを出して 1 で終わる" do
      home = Dir.mktmpdir("harness-trend-spec-home")
      begin
        out, err, status = Open3.capture3({ "HOME" => home }, RbConfig.ruby, TOOL, "2026-12-20", "2026-12-21")
        expect(status.exitstatus).not_to eq 0
        expect(out).to eq ""
        expect(err).to include(File.join(home, "work", "toypo-api", ".git", "gate", "log.jsonl"))
      ensure
        FileUtils.rm_rf(home)
      end
    end
  end

  requirement "harness-trend は、道具の側の数に判定を付けない" do
    it "道具の表の判定の欄は5項目とも — になる" do
      day = HarnessTrend::Records::Day.new(date: "2026-12-20", ok_count: 1, questions: 0, cost: 0.0)
      item = HarnessTrend::Records::Item.new(group: "tools", time: DAY, attempts: 1, duration: 60.0, changed_lines: 10, quality: false)
      empty = HarnessTrend::Records::PeriodGroup.new(items: [], days: [day])
      tools = HarnessTrend::Records::PeriodGroup.new(items: [item], days: [day])
      result = HarnessTrend::Records::Result.new(groups: { "work" => [empty, empty], "tools" => [tools, tools] },
                                                 errors: [], past_fixes_present: false)
      out = StringIO.new
      HarnessTrend::Report.new(PERIODS, result, out: out).call
      tools_part = out.string.split("## 道具").last.split("## 全体").first
      expect(tools_part.lines.grep(/^\| /).drop(1)).to all(end_with("| — |\n"))
    end
  end
end
