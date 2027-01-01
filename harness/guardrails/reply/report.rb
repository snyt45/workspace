require_relative "talk_command"
require_relative "../../tools/lib/transcript"
require_relative "writer"
require_relative "../../tools/lib/hc"
require_relative "../../tools/lib/report_store"
require_relative "../../tools/talk/report"
require_relative "../../tools/talk/work_line"

module Reply
  class Report
    QUESTION_ENDINGS = %w[？ か。].freeze
    LEAD_TAB = "lead"
    QUESTION_LINE = "返事の最後の行が「？」か「か。」で終わる"
    TITLE_LINE = /\A# \S/
    WORK_LINE = Talk::WorkLine::LINE

    Failure = Data.define(:reasons)

    def initialize(reply, transcript_path)
      @reply = reply
      @transcript = Transcript.new(transcript_path)
    end

    def call
      space = lead_space
      return nil unless space
      return nil if talk_written?

      text = report_text
      return question_failure unless text

      write_failure(text)
    end

    private

    def question_failure
      reasons = visible_lines.last&.end_with?(*QUESTION_ENDINGS) ? [QUESTION_LINE] : []
      reasons.empty? ? nil : Failure.new(reasons)
    end

    def write_failure(text)
      reason = Writer.new.call(text)
      reason ? Failure.new([reason]) : nil
    end

    def report_text
      lines = @reply.lines
      outside = outside_code(lines)
      lines.each_with_index do |line, index|
        next unless outside[index] && line.match?(TITLE_LINE)
        work_index = (index + 1...lines.size).find { !Text.trim(lines[it]).empty? }
        next unless work_index && outside[work_index] && WORK_LINE.match?(lines[work_index].chomp)
        return lines[index..].join
      end
      nil
    end

    def outside_code(lines)
      fence = nil
      lines.map do |line|
        trimmed = Text.trim(line)
        if fence
          fence = nil if trimmed.match?(/\A#{Regexp.escape(fence[0])}{#{fence.length},}\z/)
          false
        elsif (mark = trimmed.match(Talk::Report::FENCE))
          fence = mark[0]
          false
        else
          true
        end
      end
    end

    def visible_lines
      @visible_lines ||= begin
        lines = @reply.lines
        outside = outside_code(lines)
        lines.each_with_index.filter_map { |line, index| Text.trim(line) if outside[index] }
             .reject { it.start_with?(">") || it.empty? }
      end
    end

    def talk_written?
      @talk_written ||= @transcript.runs_in_turn.any? { |run| TalkCommand.report?(run.command) && run.succeeded? }
    end

    def lead_space
      space, separator, tab = terminal_where.to_s.rpartition(" / ")
      return nil if separator.empty? || tab != LEAD_TAB
      return nil unless File.directory?(ReportStore.new.folder(space))
      space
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
    SPACE = /[[:space:]]/

    def self.trim(text) = text.sub(/\A#{SPACE}+/, "").sub(/#{SPACE}+\z/, "")
  end
end
