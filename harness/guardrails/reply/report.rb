require_relative "talk_command"
require_relative "text"
require_relative "transcript"
require_relative "../../tools/lib/hc"
require_relative "../../tools/lib/report_store"

module Reply
  class Report
    STATUS_PREFIX = "Status: "
    QUESTION_ENDINGS = %w[？ か。].freeze
    LEAD_TAB = "lead"
    STATUS_LINE = "返事に「Status: 」で始まる行がある"
    QUESTION_LINE = "返事の最後の行が「？」か「か。」で終わる"

    Failure = Data.define(:reasons)

    def initialize(reply, transcript_path)
      @reply = reply
      @transcript = Transcript.new(transcript_path)
    end

    def call
      reasons = report_style_reasons
      return nil if reasons.empty?
      return nil if talk_written?
      return nil unless lead_in_talk_space?

      Failure.new(reasons)
    end

    private

    def report_style_reasons
      reasons = []
      reasons << STATUS_LINE if visible_lines.any? { it.start_with?(STATUS_PREFIX) }
      reasons << QUESTION_LINE if visible_lines.last&.end_with?(*QUESTION_ENDINGS)
      reasons
    end

    def visible_lines
      @visible_lines ||= Text.new(@reply).lines_outside_code.map { Text.trim(it) }.reject { it.start_with?(">") || it.empty? }
    end

    def talk_written?
      @transcript.runs_in_turn.any? do |run|
        TalkCommand.report?(run.command) && run.succeeded? && written_report?(run.output)
      end
    end

    def written_report?(output)
      output.lines.any? do |line|
        path = Text.trim(line)
        path.include?("/") && !path.match?(Text::SPACE) && ReportStore::REPORT_FILE.match?(File.basename(path))
      end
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
end
