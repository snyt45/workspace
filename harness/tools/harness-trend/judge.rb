require_relative "support"

module HarnessTrend
  class Judge
    IMPROVED = "良くなった"
    WORSE = "悪くなった"
    UNKNOWN = "まだ言えない"
    NOT_ENOUGH = "差が足りないか、幅がまたぐ"
    Verdict = Struct.new(:status, :note, :shortage)
    Metric = Data.define(:front, :back, :front_count, :back_count, :verdict)
    def item_metric(front, back, aggregate:) = Metric.new(front: aggregate_values(front.map(&:first), aggregate), back: aggregate_values(back.map(&:first), aggregate), front_count: front.size, back_count: back.size, verdict: item_verdict(front, back, aggregate))
    def daily_metric(front, back) = Metric.new(front: Numbers.mean(front), back: Numbers.mean(back), front_count: front.size, back_count: back.size, verdict: daily_verdict(front, back))
    def quality(front, back) = Metric.new(front: Numbers.rate(front), back: Numbers.rate(back), front_count: front.size, back_count: back.size, verdict: quality_verdict(front, back))
    def overall(quality, statuses)
      others = statuses.reject { |key, _| key == :quality }
      quality.status != WORSE && !quality.shortage && others.value?(IMPROVED) && !others.value?(WORSE)
    end
    private

    def item_verdict(front, back, aggregate)
      return shortage_note(front.size, back.size, limit(:min_items), "件", "件数") if short?(front.size, back.size, limit(:min_items))
      usable = (0..limit(:bucket_edges).size).select { |bucket| [front, back].all? { |items| bucket_count(items, bucket) >= limit(:min_bucket_items) } }
      coverage = usable.sum { |bucket| bucket_count(back, bucket) }.fdiv(back.size)
      return unknown("大きさが違う") if coverage < limit(:min_bucket_coverage)
      weights = usable.to_h { |bucket| [bucket, bucket_count(back, bucket).fdiv(back.size)] }
      judge_ratio(statistic(front, weights, aggregate), statistic(back, weights, aggregate)) { |rng| ratio_of(statistic(resample(front, usable, rng), weights, aggregate), statistic(resample(back, usable, rng), weights, aggregate)) }
    end
    def daily_verdict(front, back)
      return shortage_note(front.size, back.size, limit(:min_ok_days), "日", "日数") if short?(front.size, back.size, limit(:min_ok_days))
      judge_ratio(Numbers.mean(front), Numbers.mean(back)) { |rng| ratio_of(Numbers.mean(sample(front, rng)), Numbers.mean(sample(back, rng))) }
    end
    def quality_verdict(front, back)
      return shortage_note(front.size, back.size, limit(:min_items), "件", "件数") if short?(front.size, back.size, limit(:min_items))
      difference = Numbers.rate(back) - Numbers.rate(front)
      lower, upper = Numbers.interval(bootstrap { |rng| Numbers.rate(sample(back, rng)) - Numbers.rate(sample(front, rng)) })
      change = limit(:quality_change)
      return plain(WORSE) if difference.positive? && reached?(difference, change) && lower.positive?
      return plain(IMPROVED) if difference.negative? && reached?(-difference, change) && upper.negative?
      unknown
    end
    def judge_ratio(front_stat, back_stat)
      ratio = ratio_of(front_stat, back_stat)
      return unknown unless ratio && reached?((ratio - 1).abs, limit(:ratio_change))
      ratios = bootstrap { |rng| yield rng }.compact
      return unknown if ratios.empty?
      lower, upper = Numbers.interval(ratios)
      change, tolerance = limit(:ratio_change), limit(:tolerance)
      return plain(IMPROVED) if ratio <= 1 - change + tolerance && upper < 1
      return plain(WORSE) if ratio >= 1 + change - tolerance && lower > 1
      unknown
    end
    def shortage_note(front_count, back_count, required, unit, word)
      sides = [[front_count, "前"], [back_count, "後"]].filter_map { |count, name| "#{name}があと#{required - count}#{unit}" if count < required }
      Verdict.new(UNKNOWN, "#{word}が足りない（#{sides.join('・')}）", true)
    end
    def unknown(note = NOT_ENOUGH) = Verdict.new(UNKNOWN, note, false)
    def plain(status) = Verdict.new(status, nil, false)
    def limit(key) = Rules.limit(key)
    def short?(front_count, back_count, required) = front_count < required || back_count < required
    def reached?(difference, threshold) = difference + limit(:tolerance) >= threshold
    def bucket_count(items, bucket) = items.count { |_, item_bucket| item_bucket == bucket }
    def aggregate_values(values, aggregate) = aggregate == :median ? Numbers.median(values) : Numbers.mean(values)
    def sample(values, rng) = Array.new(values.size) { values[rng.rand(values.size)] }
    def statistic(items, weights, aggregate) = weights.sum { |bucket, weight| weight * aggregate_values(items.select { |_, item_bucket| item_bucket == bucket }.map(&:first), aggregate) }
    def resample(items, usable, rng)
      usable.flat_map do |bucket|
        values = items.select { |_, item_bucket| item_bucket == bucket }
        Array.new(values.size) { values[rng.rand(values.size)] }
      end
    end
    def ratio_of(front, back) = front.nil? || back.nil? || front <= 0 ? nil : back.fdiv(front)
    def bootstrap
      rng = Random.new(limit(:seed))
      Array.new(limit(:rounds)) { yield rng }
    end
  end
end
