require_relative "failed"
require_relative "inbox"
require_relative "report"
require_relative "space"

module Talk
  class Cli
    USAGE = <<~TEXT
      talk - write one report (and one question) to the report window of this herdr space
      usage: talk < report.md    prints the written file
      The space needs its folder, made by hand: #{Inbox::DEFAULT_ROOT}/<space name>/ (TALK_ROOT moves talk/).
      It keeps the newest #{Inbox::KEEP} reports.
      The first line must be "# title". Under "## #{Report::PROGRESS}", #{Report::STATES.invert.map { |state, mark| "\"- [#{mark}]\" is #{state}" }.join(", ")}.
      "## #{Report::QUESTION}" must be the last heading; #{Report::META.keys.join(" and ")} are optional. Everything else is shown as Markdown. A sample follows.
    TEXT

    SAMPLE = File.join(__dir__, "sample.md")

    def initialize(args, input: $stdin)
      @args = args
      @input = input
    end

    def call
      return show_usage if @args == ["-h"] || @args == ["--help"]
      write_report
      0
    rescue Failed => e
      warn "talk: #{e.message}"
      1
    end

    private

    def show_usage
      puts USAGE, "", File.read(SAMPLE)
      0
    end

    def write_report
      raise Failed, "usage: talk < report.md (talk --help)" unless @args.empty? && !@input.tty?
      inbox = Inbox.new(Space.new.name)
      report = Report.new(@input.read).to_h
      unanswered = inbox.unanswered_question
      puts inbox.write(report)
      warn "talk: 返事の無いまま、前の質問が窓から消えました: #{unanswered}" if unanswered
    end
  end
end
