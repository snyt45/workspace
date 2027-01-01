require_relative "talk_command"
require_relative "transcript"
require_relative "../../tools/lib/hc"
require_relative "../../tools/lib/report_store"

module Reply
  class Report
    QUESTION_ENDINGS = %w[？ か。].freeze
    LEAD_TAB = "lead"
    QUESTION_LINE = "返事の最後の行が「？」か「か。」で終わる"
    MISSING_TITLE = "返事に、書いた報告の題が無い"
    MISSING_BODY = "返事に、書いた報告の全文が無い"
    EXAMPLE_LINES = 3
    DETAILS_START = "<details>"
    DETAILS_END = "</details>"
    DECORATION = /[[:space:]#*_`|>~+\-\\]/
    ORDERED_MARKER = /\A[[:space:]]*\d+[.)][[:space:]]+/

    Failure = Data.define(:reasons)

    def initialize(reply, transcript_path)
      @reply = reply
      @transcript = Transcript.new(transcript_path)
    end

    def call
      return nil unless lead_in_talk_space?

      reasons = talk_written? ? report_reasons : report_style_reasons
      return nil if reasons.empty?

      Failure.new(reasons)
    end

    private

    def report_style_reasons
      visible_lines.last&.end_with?(*QUESTION_ENDINGS) ? [QUESTION_LINE] : []
    end

    def report_reasons = report_paths.flat_map { |path| reasons_for(path) }

    def reasons_for(path)
      lines = text_lines(path)
      return title_reasons(path) if lines.nil?

      missing = missing_lines(lines)
      missing.empty? ? [] : [missing_body_reason(path, missing)]
    end

    def title_reasons(path)
      title = title_of(path)
      title.nil? || @reply.include?(title) ? [] : ["#{MISSING_TITLE}（#{title}）"]
    end

    def text_lines(path)
      lines_outside_details(File.read(ReportStore.beside(path, "md"), encoding: "UTF-8"))
    rescue SystemCallError, ArgumentError
      nil
    end

    def lines_outside_details(text)
      lines = text.lines.map { Text.trim(it) }
      excluded = excluded_lines(details_markers(lines))
      lines.each_with_index.filter_map { |line, index| line if !excluded[index] && !line.empty? }
    end

    def details_markers(lines)
      fence = nil
      lines.each_with_index.filter_map do |line, index|
        if fence
          fence = nil if closes_fence?(line, fence)
          next
        end
        fence = line[/\A(?:`{3,}|~{3,})/]
        next if fence

        kind = line == DETAILS_START ? :open : (:close if line == DETAILS_END)
        [kind, index] if kind
      end
    end

    def closes_fence?(line, fence) = line.match?(/\A#{Regexp.escape(fence[0])}{#{fence.length},}\z/)

    def excluded_lines(markers)
      excluded = {}
      stack = []
      markers.each do |kind, index|
        if kind == :open
          stack << index
        elsif stack.any?
          (stack.pop..index).each { |at| excluded[at] = true }
        end
      end
      excluded
    end

    def missing_lines(lines)
      lines.reject { |line| compact_reply.include?(compact(line)) }
    end

    def missing_body_reason(path, missing)
      examples = missing.first(EXAMPLE_LINES).join(" / ")
      rest = missing.size > EXAMPLE_LINES ? " ほか#{missing.size - EXAMPLE_LINES}行" : ""
      "#{MISSING_BODY}（例: #{examples}#{rest}）。全文: #{ReportStore.beside(path, 'md')}"
    end

    def compact_reply = @compact_reply ||= @reply.lines.map { compact(it) }.join

    def compact(line) = line.sub(ORDERED_MARKER, "").gsub(DECORATION, "")

    def visible_lines
      @visible_lines ||= Text.new(@reply).lines_outside_code.map { Text.trim(it) }.reject { it.start_with?(">") || it.empty? }
    end

    def talk_written? = report_paths.any?

    def report_paths
      @report_paths ||= @transcript.runs_in_turn.flat_map do |run|
        next [] unless TalkCommand.report?(run.command) && run.succeeded?

        paths_in(run.output)
      end
    end

    def paths_in(output)
      output.lines.filter_map do |line|
        path = Text.trim(line)
        next unless path.include?("/") && !path.match?(Text::SPACE) && ReportStore::REPORT_FILE.match?(File.basename(path))

        path
      end
    end

    def title_of(path)
      JSON.parse(File.read(path))["title"]
    rescue JSON::ParserError, SystemCallError
      nil
    end

    def lead_in_talk_space?
      space, separator, tab = terminal_where.to_s.rpartition(" / ")
      return false if separator.empty? || tab != LEAD_TAB

      File.directory?(ReportStore.new.folder(space))
    end

    def terminal_where
      terminal = ENV["HC_TERMINAL_ID"].to_s
      return nil if terminal.empty?

      data = Hc.json("get", terminal, "--json", err: File::NULL)
      labels = data["labels"] if data.is_a?(Hash)
      labels["where"].to_s if labels.is_a?(Hash)
    rescue Hc::Failed, SystemCallError, JSON::ParserError
      nil
    end
  end

  class Text
    FENCE = "```"
    LINE_BREAK = /\r\n|\n|\r/
    SPACE = /[[:space:]]/

    def self.trim(text) = text.sub(/\A#{SPACE}+/, "").sub(/#{SPACE}+\z/, "")

    def initialize(reply)
      @reply = reply
    end

    # 例: "a\n```\nb\n```\nc" → ["a", "c"]（コードの囲みの行と中は返さない）
    def lines_outside_code
      in_code = false
      @reply.split(LINE_BREAK).reject do |line|
        fence = self.class.trim(line).start_with?(FENCE)
        in_code = !in_code if fence
        fence || in_code
      end
    end
  end
end
