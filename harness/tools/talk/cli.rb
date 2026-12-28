require_relative "browser"
require_relative "failed"
require_relative "inbox"
require_relative "page"
require_relative "report"
require_relative "screenshot"
require_relative "show"
require_relative "shown_report"
require_relative "space"

module Talk
  class Cli
    USAGE = <<~TEXT
      talk - write one report (and its questions) to the report window of this herdr space
      usage: talk < report.md       prints the written report
             talk --html file.html < report.md
                                    shows file.html as an image above the Markdown of report.md
      Each report is also written as one page (<name>.html next to <name>.json): file.html above the Markdown.
      Local images read by file.html are put inside the page, and a missing one is refused.
      The page reads no other file and no network.
             talk show report.json  shows the page of a written report in this terminal until the page closes
             talk turn report.json  replaces the page that talk show is showing
             talk answered "text"   writes text as the reply to the newest report, prints the written file
      The space needs its folder, made by hand: #{Inbox::DEFAULT_ROOT}/<space name>/ (TALK_ROOT moves talk/).
      It keeps the newest #{Inbox::KEEP} reports.
      The first line must be "# title".
      "## #{Report::QUESTION}" must be the last heading. Under it, write one line for one question, or "1. " numbered lines for two or more.
      #{Report::META.keys.join(" and ")} are optional and apply to every question of the report. Everything else is shown as Markdown.
      Questions of the previous report that got no reply are kept after the questions of the new one.
      file.html is only the content: no <!doctype>, <head> or colors of the page. It is shot #{Screenshot::WIDTH}px wide on a transparent
      background with #{Page::FONT} and styled headings, tables and code. Colors: #{Page::COLORS}.
      vh, vmin and vmax cannot be used.
      A sample of file.html, then one of report.md, follows.
    TEXT

    SAMPLE = File.join(__dir__, "sample.md")
    HTML_SAMPLE = File.join(__dir__, "sample.html")

    def initialize(args, input: $stdin)
      @args = args
      @input = input
    end

    def call
      return show_usage if [["-h"], ["--help"], ["answered", "-h"], ["answered", "--help"]].include?(@args)
      run_command
    rescue Failed => e
      warn "talk: #{e.message}"
      1
    end

    private

    def run_command
      case @args
      in ["show", path] then return Show.new(path).call
      in ["turn", path] then Browser.new.turn(ShownReport.new(path).page_url)
      in ["answered", *] then write_answer
      else write_report
      end
      0
    end

    def show_usage
      puts USAGE, "", File.read(HTML_SAMPLE), "", File.read(SAMPLE)
      0
    end

    def write_report
      raise Failed, "usage: talk [--html file.html] < report.md (talk --help)" unless report_arguments? && !@input.tty?
      inbox = open_inbox
      report = Report.new(@input.read).to_h
      page = Page.new(title: report["title"], body: report["body"], html_file: @args[1]).to_html
      return puts(write_to(inbox, report, page:)) unless @args.first
      inbox.with_temporary_image do |png|
        shot = Screenshot.new(@args[1])
        shot.save(png)
        puts write_to(inbox, report, page:, image: { file: png, size: { "width" => shot.width, "height" => shot.height } })
      end
    end

    def report_arguments? = @args.empty? || (@args.size == 2 && @args.first == "--html")

    def write_to(inbox, report, page:, image: nil)
      report["questions"] += inbox.unanswered_questions
      inbox.write(report, page:, image:)
    end

    def write_answer
      text = @args[1].to_s.strip
      raise Failed, "usage: talk answered \"text\" (talk --help)" unless @args.size == 2 && !text.empty?
      puts open_inbox.answer(text)
    end

    def open_inbox = Inbox.new(Space.new.name)
  end
end
