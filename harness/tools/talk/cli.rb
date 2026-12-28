require_relative "failed"
require_relative "inbox"
require_relative "report"
require_relative "space"

module Talk
  class Cli
    USAGE = <<~TEXT
      talk - write one report (and its questions) to the report window of this herdr space
      usage: talk < report.md       prints the written report
             talk answered "text"   writes text as the reply to the newest report, prints the written file
      The space needs its folder, made by hand: #{Inbox::DEFAULT_ROOT}/<space name>/ (TALK_ROOT moves talk/).
      It keeps the newest #{Inbox::KEEP} reports.
      The first line must be "# title". Under "## #{Report::PROGRESS}", #{Report::STATES.invert.map { |state, mark| "\"- [#{mark}]\" is #{state}" }.join(", ")}.
      "## #{Report::QUESTION}" must be the last heading. Under it, write one line for one question, or "1. " numbered lines for two or more.
      #{Report::META.keys.join(" and ")} are optional and apply to every question of the report. Everything else is shown as Markdown.
      Questions of the previous report that got no reply are kept after the questions of the new one. A sample follows.
    TEXT

    SAMPLE = File.join(__dir__, "sample.md")

    def initialize(args, input: $stdin)
      @args = args
      @input = input
    end

    def call
      return show_usage if [["-h"], ["--help"], ["answered", "-h"], ["answered", "--help"]].include?(@args)
      @args.first == "answered" ? write_answer : write_report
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
      inbox = open_inbox
      report = Report.new(@input.read).to_h
      report["questions"] += inbox.unanswered_questions
      puts inbox.write(report)
    end

    def write_answer
      text = @args[1].to_s.strip
      raise Failed, "usage: talk answered \"text\" (talk --help)" unless @args.size == 2 && !text.empty?
      puts open_inbox.answer(text)
    end

    def open_inbox = Inbox.new(Space.new.name)
  end
end
