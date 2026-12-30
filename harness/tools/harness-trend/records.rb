require "open3"
require_relative "conversations"
require_relative "support"

module HarnessTrend
  class Records
    Item = Data.define(:group, :time, :attempts, :duration, :changed_lines, :quality)
    Day = Data.define(:date, :ok_count, :questions, :cost)
    PeriodGroup = Data.define(:items, :days)
    Result = Data.define(:groups, :errors, :past_fixes_present)
    PAST_FIXES = File.join(File.expand_path("../../..", File.realpath(__dir__)), "docs/plans/harness-tenfold/past-fixes.tsv")
    def initialize(periods, now: Time.now)
      @periods, @now, @errors = periods, now, []
      @days = periods.flat_map { |period| period.day_list.map(&:to_s) }.to_h { |day| [day, true] }
    end
    def call
      conversations = Conversations.new(@periods).call
      @errors.concat(conversations.errors)
      gate = read_gate_logs
      past_present, past_fixes = read_past_fixes
      past_fixes.each { |repo, rows| gate[:fixes][repo].concat(rows) }
      daily = build_daily(gate, conversations.tokens)
      items = enrich(gate[:ok_entries], conversations.gate_starts, gate[:fixes])
      groups = Repos::GROUPS.values.uniq.to_h { |group| [group, @periods.map { |period| period_group(group, period, items, daily) }] }
      Result.new(groups:, errors: @errors, past_fixes_present: past_present)
    end
    private
    def guarded(path)
      yield
    rescue SystemCallError, IOError, JSON::ParserError
      @errors << path
      nil
    end
    def period_group(group, period, items, daily)
      days = period.day_list.map do |date|
        key = date.to_s
        first = daily[:talk_first][group]
        Day.new(date: key, ok_count: daily[:ok_counts][[key, group]] || 0, questions: first && key >= first ? (daily[:questions][[key, group]] || 0) : nil, cost: daily[:costs][[key, group]] || 0.0)
      end
      PeriodGroup.new(items: items.select { |item| item.group == group && period.include?(item.time) }, days:)
    end
    def read_gate_logs
      result = { ok_entries: [], review_cost: Hash.new(0.0), fixes: Hash.new { |hash, key| hash[key] = [] } }
      Repos::ALL.each do |repo|
        file = File.join(Repos.dir(repo), ".git", "gate", "log.jsonl")
        next @errors << file unless File.file?(file)
        guarded(file) do
          File.readlines(file, chomp: true, encoding: "UTF-8").each_with_index do |line, index|
            data = Json.parse(line)
            time = data.is_a?(Hash) ? Json.time(data["time"]) : nil
            next @errors << "#{file}:#{index + 1}" unless time
            result[:ok_entries] << { repo:, group: Repos::GROUPS.fetch(repo), time:, attempts: Array(data["attempts"]).size, plan_file: data["plan_file"], commit: data["commit"] } if data["outcome"] == "ok" && @days[Json.day(time)]
            Array(data["fixes"]).grep(String).each { |sha| result[:fixes][repo] << [sha, time] }
            add_review_cost(data, repo, time, result[:review_cost])
          end
        end
      end
      result
    end
    def add_review_cost(data, repo, time, costs)
      day = Json.day(time)
      spending = Array(data["attempts"]).sum { |attempt| Array(attempt["spendings"]).sum { |entry| (entry["modelUsage"] || {}).values.sum { |model| Rules.weighted_tokens(model["inputTokens"].to_i, model["outputTokens"].to_i, model["cacheReadInputTokens"].to_i, model["cacheCreationInputTokens"].to_i) } } }
      costs[[day, Repos::GROUPS.fetch(repo)]] += spending if @days[day] && spending.positive?
    end
    def read_past_fixes
      return [false, {}] unless File.file?(PAST_FIXES)
      rows = guarded(PAST_FIXES) do
        File.readlines(PAST_FIXES, chomp: true, encoding: "UTF-8").each_with_index.filter_map do |line, index|
          orig, _, time_text, = line.split("\t", -1)
          next unless orig.to_s.match?(/\A[0-9a-f]{7,40}\z/i)
          time = orig.match?(/\A[0-9a-f]{40}\z/i) && Json.time(time_text)
          @errors << "#{PAST_FIXES}:#{index + 1}" unless time
          [orig, time] if time
        end
      end
      rows ? [true, { "toypo-api" => rows }] : [false, {}]
    end
    def build_daily(gate, conversation_tokens)
      questions, talk_first = read_talk
      ok_counts = Hash.new(0)
      gate[:ok_entries].each { |entry| ok_counts[[Json.day(entry[:time]), entry[:group]]] += 1 }
      costs = Hash.new(0.0)
      conversation_tokens.each { |(day, repo), values| costs[[day, Repos::GROUPS[repo]]] += Rules.weighted_tokens(*values) if Repos::GROUPS[repo] && @days[day] }
      gate[:review_cost].each { |key, cost| costs[key] += cost }
      { ok_counts:, questions:, costs:, talk_first: }
    end
    def read_talk
      questions = Hash.new(0)
      first_days = {}
      talk_dir = File.join(Dir.home, ".local/state/herdr-app/talk")
      unless Dir.exist?(talk_dir)
        @errors << talk_dir
        return [questions, first_days]
      end
      Dir.children(talk_dir).each do |folder|
        group = Repos::GROUPS[folder.delete_prefix(".")]
        next unless group
        Dir.glob(File.join(talk_dir, folder, "*.json")).each do |path|
          raw_day = path[%r{/(\d{8})-\d{6}\.json\z}, 1]
          next unless raw_day
          day = Date.strptime(raw_day, "%Y%m%d").to_s
          first_days[group] = [first_days[group], day].compact.min
          next unless @days[day]
          data = guarded(path) { JSON.parse(File.read(path, encoding: "UTF-8")) }
          questions[[day, group]] += Array(data["questions"]).size if data.is_a?(Hash)
          @errors << path if data && !data.is_a?(Hash)
        end
      end
      [questions, first_days]
    rescue SystemCallError
      @errors << talk_dir
      [Hash.new(0), {}]
    end
    def enrich(entries, gate_starts, fixes)
      entries.map do |entry|
        Item.new(group: entry[:group], time: entry[:time], attempts: entry[:attempts], duration: duration_of(entry, gate_starts), changed_lines: changed_lines(entry[:repo], entry[:commit]), quality: quality_of(entry, fixes[entry[:repo]] || []))
      end
    end
    def duration_of(entry, gate_starts)
      basename = File.basename(entry[:plan_file].to_s)
      return nil if basename.empty?
      ok_time = entry[:time].to_f
      starts = gate_starts.select { |ts, command| ts <= ok_time && ok_time - ts <= Rules::GATE_START_WINDOW && start_command_for?(command, basename) }.map(&:first)
      starts.empty? ? nil : ok_time - starts.min
    end
    def start_command_for?(command, basename)
      return true if command.lines.any? { |line| line.include?("gate start") && line.include?(basename) }
      match = command.match(/gate start\s+\$\{?(\w+)\}?/)
      match ? command.match?(/(?:^|[\s;])#{Regexp.escape(match[1])}=[^\n]*#{Regexp.escape(basename)}/) : false
    end
    def changed_lines(repo, commit)
      @line_counts ||= {}
      key = [repo, commit]
      return @line_counts[key] if @line_counts.key?(key)
      out, status = Open3.capture2("git", "-C", Repos.dir(repo), "show", "--numstat", "--format=", commit.to_s)
      unless status.success?
        @errors << "変更行数（#{repo} #{commit}）"
        return @line_counts[key] = nil
      end
      @line_counts[key] = out.lines.sum { |line| line.split("\t", 3).first(2).sum(&:to_i) }
    end
    def quality_of(entry, fixes)
      deadline = entry[:time] + Rules.limit(:quality_window)
      return nil if deadline > @now
      fixes.any? { |sha, time| time > entry[:time] && time <= deadline && same_commit?(entry[:repo], sha, entry[:commit]) }
    end
    def same_commit?(repo, left, right)
      left, right = left.to_s.downcase, right.to_s.downcase
      return false if left.empty? || right.empty?
      return true if left == right || (left.size >= 7 && right.size >= 7 && (left.start_with?(right) || right.start_with?(left)))
      left_patch = patch_id(repo, left)
      !left_patch.nil? && left_patch == patch_id(repo, right)
    end
    def patch_id(repo, commit)
      @patch_ids ||= {}
      key = [repo, commit]
      return @patch_ids[key] if @patch_ids.key?(key)
      patch, status = Open3.capture2("git", "-C", Repos.dir(repo), "show", "--format=", "--patch", commit)
      @patch_ids[key] = status.success? ? Open3.capture2("git", "patch-id", "--stable", stdin_data: patch).then { |out, id_status| out.split.first if id_status.success? } : nil
    end
  end
end
