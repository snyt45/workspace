require_relative "judge"
require_relative "support"

module HarnessTrend
  class Report
    GROUP_LABELS = { "work" => "仕事（toypo-api）", "tools" => "道具（dotfiles + herdr-mods）" }.freeze
    ITEM_NAMES = { speed: "速さ", retry: "やり直し", questions: "聞いた回数", cost: "費用", quality: "質" }.freeze
    def initialize(periods, result, out: $stdout)
      @periods, @result, @out = periods, result, out
      @judge = Judge.new
    end
    def call
      @out.puts "# ハーネスが良くなっているか", "", "前: #{@periods[0].label}", "後: #{@periods[1].label}", ""
      @result.groups.each { |group, groups| print_group(group, groups) }
      print_overall
      @out.puts "## 数え方と判定の線", "", "- 判定の線は docs/plans/harness-tenfold.md の「判定の線」のとおり。費用と聞いた回数は作業の大きさをそろえられない。", ""
    end
    private

    def print_group(group, groups)
      front, back = groups
      judged = group == "work"
      metrics = {
        speed: ["速さ（分）", @judge.item_metric(speed_items(front), speed_items(back), aggregate: :median), :format_minutes],
        retry: ["やり直し（check回数/件）", @judge.item_metric(retry_items(front), retry_items(back), aggregate: :mean), :format_number],
        questions: ["聞いた回数（回/ok日）", @judge.daily_metric(question_days(front), question_days(back)), :format_number],
        cost: ["費用（重み付きトークン/ok日）", @judge.daily_metric(cost_days(front), cost_days(back)), :format_tokens],
        quality: ["質（#{Rules.limit(:quality_window) / 86_400}日以内に直された割合）", @judge.quality(quality_flags(front, group, 0), quality_flags(back, group, 1)), :format_percent]
      }
      @work = metrics.transform_values { |value| value[1].verdict } if judged
      @out.puts "## #{GROUP_LABELS.fetch(group)}", "", "| 項目 | 前 | 後 | 件数 前 | 件数 後 | 判定 |", "|---|---:|---:|---:|---:|---|"
      metrics.each do |_, (name, metric, formatter)|
        verdict = judged ? metric.verdict : nil
        text = verdict ? (verdict.note ? "#{verdict.status}（#{verdict.note}）" : verdict.status) : "—"
        @out.puts "| #{name} | #{send(formatter, metric.front)} | #{send(formatter, metric.back)} | #{metric.front_count} | #{metric.back_count} | #{text} |"
      end
      @out.puts "", "- ok の件数: 前 #{groups[0].items.size}、後 #{groups[1].items.size}", "- 速さの件数は、会話の記録に gate start の時刻が見つかった作業の数。", ""
    end
    def print_overall
      quality = @work.fetch(:quality)
      statuses = @work.transform_values(&:status)
      @out.puts "## 全体", ""
      @out.puts(@judge.overall(quality, statuses) ? "- 全体: #{Judge::IMPROVED}" : "- 全体: #{Judge::IMPROVED}とは言えない（#{overall_reason(quality, statuses)}）")
      @out.puts "- 直させた回数: 数えられない（会話の記録に、誰が書いたかと直させたかの印が無い）", ""
    end
    def overall_reason(quality, statuses)
      return "質が「#{Judge::WORSE}」" if quality.status == Judge::WORSE
      return "質の件数が足りない" if quality.shortage
      others = statuses.reject { |key, _| key == :quality }
      worse = others.select { |_, status| status == Judge::WORSE }.keys.map { |key| ITEM_NAMES.fetch(key) }
      worse.empty? ? "#{Judge::IMPROVED}と言える項目が無い" : "#{worse.join('・')}が「#{Judge::WORSE}」"
    end
    def speed_items(data) = data.items.filter_map { |item| [item.duration, Rules.bucket_of(item.changed_lines)] if item.duration && item.changed_lines }
    def retry_items(data) = data.items.filter_map { |item| [item.attempts, Rules.bucket_of(item.changed_lines)] if item.changed_lines }
    def question_days(data) = ok_days(data).filter_map { |day| day.questions.fdiv(day.ok_count) unless day.questions.nil? }
    def cost_days(data) = ok_days(data).map { |day| day.cost / day.ok_count }
    def ok_days(data) = data.days.select { |day| day.ok_count.positive? }
    def quality_flags(data, group, index) = group == "work" && index.zero? && !@result.past_fixes_present ? [] : data.items.map(&:quality).compact
    def format_minutes(seconds) = seconds.nil? ? "-" : format("%.1f", seconds / 60.0)
    def format_number(value, digits = 2) = value.nil? ? "-" : (value == value.to_i ? value.to_i.to_s : format("%.#{digits}f", value))
    def format_tokens(value) = value.nil? ? "-" : (number = value.round; number >= 1_000_000 ? format("%.2fM", number / 1_000_000.0) : number >= 10_000 ? format("%.1f万", number / 10_000.0) : number.to_s)
    def format_percent(value) = value.nil? ? "-" : format("%.1f%%", value * 100)
  end
end
