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
    MISSING_TITLE = "返事に、書いた報告の題が無い"

    Failure = Data.define(:reasons)

    def initialize(reply, transcript_path)
      @reply = reply
      @transcript = Transcript.new(transcript_path)
    end

    def call
      return nil unless lead_in_talk_space?

      reasons = talk_written? ? missing_title_reasons : report_style_reasons
      return nil if reasons.empty?

      Failure.new(reasons)
    end

    private

    def report_style_reasons
      reasons = []
      reasons << STATUS_LINE if visible_lines.any? { it.start_with?(STATUS_PREFIX) }
      reasons << QUESTION_LINE if visible_lines.last&.end_with?(*QUESTION_ENDINGS)
      reasons
    end

    def missing_title_reasons
      report_titles.reject { |title| @reply.include?(title) }.map { |title| "#{MISSING_TITLE}（#{title}）" }
    end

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

    def report_titles = report_paths.filter_map { title_of(it) }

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
end
