require_relative "../../test/spec_helper"
require_relative "judge"

RSpec.part do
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
end
