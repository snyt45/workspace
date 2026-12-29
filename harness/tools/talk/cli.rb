require_relative "browser"
require_relative "failed"
require_relative "inbox"
require_relative "page"
require_relative "report"
require_relative "report_text"
require_relative "show"
require_relative "shown_report"
require_relative "space"
require_relative "work_line"

module Talk
  class Cli
    ANSWERED_USAGE = "usage: talk answered --topic 作業の名前 \"text\" (talk --help)"
    USAGE = <<~TEXT
      talk - write one report (and its questions) to the report window of this herdr space
      usage: talk < report.md       prints the written report
             talk --html file.html < report.md
                                    puts file.html above the Markdown of report.md on the page
      Each report is also written as one page (<name>.html next to <name>.json): file.html above the Markdown.
      The same content is written as text to <name>.md: title, file.html as Markdown, report.md, questions.
             talk print             prints the .md of the newest report
      Local images read by file.html are put inside the page, and a missing one is refused.
             talk show report.json  shows the page of a written report in this terminal until the page closes
             talk turn report.json  replaces the page that talk show is showing
             talk answered --topic name "text"
                                    writes text as the reply to every report of the work that has an unanswered
                                    question, and prints the written files
      The space needs its folder, made by hand: #{ReportStore::DEFAULT_ROOT}/<space name>/ (TALK_ROOT moves talk/).
      It keeps #{Inbox::KEEP} reports, removing the oldest ones with no unanswered question first.
      A report with an unanswered question is never removed.
      The first line must be "# title".
      The next line (blank lines may come between) says which work the report is about. One report is about one work.
        新しい作業: name     starts a work. name is 1-#{WorkLine::NAME_WIDTH} wide, counted like a question title
        作業: name           a report of a work that is already here (this also reopens a finished one)
        作業: name、終了     the last report of the work (新しい作業: name、終了 starts and ends a work in one report)
      A report without this line is refused. An older report in the space that has no work name goes by its title.
      "## #{Report::QUESTION}" must be the last heading. Under it, write one "### title" block for each question:
      the lines of the block are the material to choose from, and each "- " line is an answer (the first one is your proposal).
      #{Question::META.keys.map { "\"#{it}: \"" }.join(" and ")} belong to the question above them. Material, answers and both of these are optional.
      Widths, a half-width character counting 0.5: title 1-#{Question::TITLE_WIDTH}, material #{Question::WHY_WIDTH}, answer #{Question::ANSWER_WIDTH}; 2 or 3 answers, or none.
      The one-line form also works (one line, or "1. " numbered lines; #{Question::META.keys.join(" and ")} then apply to all). Everything else is shown as Markdown.
      A question stays in the report that asked it and is not copied to later reports.
      After a reply to only some of the questions of a report, the rest of them stay unanswered there.
      file.html is only the content: no <!doctype>, <head> or colors of the page. It is put on a dark page at most #{Page::WIDTH}px wide
      with #{Page::FONT} and styled headings, tables and code. Colors: #{Page::COLORS}.
      Code is colored when its language is written: ```ruby in report.md, <pre><code class="language-ruby"> in file.html.
      Languages: ruby erb javascript typescript tsx json yaml sh sql html css diff lua terraform (or rb js ts yml bash zsh tf).
      In file.html, write < and & inside such code as &lt; and &amp;.
      Scripts and CSS in file.html work, so things can be clicked and can move.
      Outside files and the network do not work: the page loads nothing from them. Escape closes the page.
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
      in ["print"] then puts ShownReport.new(open_inbox.newest_report).markdown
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
      report = Report.new(@input.read, work_names: inbox.work_names).to_h
      page = Page.new(title: report["title"], body: report["body"], html_file: @args[1]).render
      text = ReportText.new(report, html_markdown: page.source_markdown).to_s
      puts inbox.write(report, page: page.html, text:)
    end

    def report_arguments? = @args.empty? || (@args.size == 2 && @args.first == "--html")

    def write_answer
      return refuse_no_work unless @args.include?("--topic")
      case @args.drop(1).map(&:strip)
      in ["--topic", work, text] unless text.empty? then puts open_inbox.answer(work, text)
      else raise Failed, ANSWERED_USAGE
      end
    end

    def refuse_no_work
      names = open_inbox.unanswered_work_names.list("答えていない質問のある作業")
      raise Failed, "--topic で作業の名前を書いてください\n#{names}\n#{ANSWERED_USAGE}"
    end

    def open_inbox = Inbox.new(Space.new.name)
  end
end
