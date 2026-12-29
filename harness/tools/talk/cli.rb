require_relative "browser"
require_relative "choice"
require_relative "failed"
require_relative "inbox"
require_relative "page"
require_relative "question"
require_relative "report"
require_relative "report_text"
require_relative "show"
require_relative "shown_report"
require_relative "space"
require_relative "work_line"

module Talk
  class Cli
    ANSWERED_USAGE = "usage: talk answered --topic 作業の名前 \"text\" (talk --help)"
    SHOW_USAGE = "usage: talk show|turn report.json [--question number] (number is 0 or more, talk --help)"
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
             --question number (show and turn) shows only the table of one question. number counts "questions"
                                    of report.json from 1; 0, or a question without a table, shows none.
                                    Without --question, the page shows the tables of all the questions.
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
      "## #{Report::QUESTION}" must be the last heading. Under it, write one "### title" block for each question.
      「- 」の行が答えで、先頭がリードの案。欄は1行に1つ。

      案を選ぶ質問:
        例: 実在の物で、今どうなっているか。どの答えでも同じ事もここに1回だけ書く
        - 答え: この答えを選ぶと例がどう変わるか（最初の「: 」か「：」で分ける）
        推す理由: 先頭の答えを推す理由（#{Choice::REASON_WIDTH}字まで）
        前の決定: この答えに関わる、前に決めた事。無ければ「無し」
        根拠: ファイルかコミットを「、」で区切る。後ろの行の番号（:12、:12-30）は付けてよい
              行の番号の後ろに「（文）」を付けると、文を場所より先に出す（文の中の「、」では区切らない）
              行の番号のあるファイルが1つでもあれば、「根拠 3件」のように件数だけを見出しに書いた閉じた開閉1つにまとめ、開くと文・場所・前後3行の色付きのコードを上から順に並べる。1つも無ければ書かれた文字のまま出す
        調べても決まらない時は、「推す理由:」の代わりに「推し: 未確認。何が分かれば決まるか」（#{Choice::REASON_WIDTH}字まで）。「根拠:」は無くてよい
        答えの並びの無い質問は、「例:」「前の決定:」「推し: 未確認」を書く

      確認の質問（先頭の答えが #{Question::CONFIRM_ENDINGS.map { "「#{it}」" }.join} のどれかで終わり、上の欄と結果が1つも無い物）:
        材料の文（#{Question::WHY_WIDTH}字まで）と「- 答え」を書く

      どちらにも #{Question::META.keys.map { "\"#{it}: \"" }.join(" と ")} を書ける（無くてよい）。
      Widths, a half-width character counting 0.5: title 1-#{Question::TITLE_WIDTH}, answer #{Question::ANSWER_WIDTH}; 2 or 3 answers, or none.

      断る条件（何も書かない）:
        案を選ぶ質問に、例・答えごとの結果・推す理由・前の決定・根拠のどれかが無い
        根拠に、見つからないファイルかコミットがある（見つからない場所を全部書き、今いるフォルダ、そのリポジトリの一番上、絶対パス、~/ で探す）
        根拠の行の番号が、ファイルの行の数を超えている（場所とファイルの行の数を書く）
        「推し: 未確認。」の後が空、または「推す理由:」と両方ある
        案を選ぶ質問に、欄の名前の無い文の行がある（「例:」か本文へ移す）
        字数か答えの数が上の決まりを超える、答えが #{Question::VAGUE_ANSWERS.join(" ")} のどれか、同じ題か同じ答えがある
        「## #{Report::QUESTION}」の下が「### 題」の形でない

      Everything else is shown as Markdown.
      本文の表: 先頭の列の見出しを「場所」にした表は、行の番号のあるファイルが1つでもあれば、「読む順 4件」のように表の行の数だけを見出しに書いた閉じた開閉1つにする。
        開くと、表の行を書かれた順に枠線の無い縦の並びで出し、1件ごとに、2列目より後ろの欄の文・場所（パスと行の番号）・コードを上から順に並べる。
        行の番号の無い行は、開閉の中で文と場所だけを出す。1つの行に場所が2つ以上あれば、文は1回だけ出し、場所とコードの組を書かれた順に並べる。
        場所は、今いるフォルダ、そのリポジトリの一番上、絶対パス、~/ で探す。
        別の作業場所のファイルは、絶対パスか ~/ で書く（main の作業場所から短いパスで書くと、main のコードを読む）。
        見出しが「場所」でない表と、行の番号のあるファイルが1つも無い表は、今と同じ表のまま出す。
        コードの囲み（```）の中の表は、書かれた文字のまま出す。talk print は、表を、書かれた Markdown の表のまま出す。
        表で断る条件（何も書かない）: 行の番号のあるファイルが見つからない時は、見つからない場所を全部書いて断る。
                                   行の番号がファイルの行の数を超えている時は、場所とファイルの行の数を書いて断る。
                                   行の番号が0か逆順の時は、1から始めて小さい順に書くよう伝えて断る。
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
    SAMPLE_FOLDER = "{talk}"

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
      in ["show", path, *options] then return Show.new(path, question: question_number(options)).call
      in ["turn", path, *options] then Browser.new.turn(ShownReport.new(path).url(question_number(options)))
      in ["answered", *] then write_answer
      in ["print"] then puts ShownReport.new(open_inbox.newest_report).markdown
      else write_report
      end
      0
    end

    def question_number(options)
      case options
      in [] then nil
      in ["--question", /\A\d+\z/ => number] then number.to_i
      else raise Failed, SHOW_USAGE
      end
    end

    def show_usage
      puts USAGE, "", File.read(HTML_SAMPLE), "", sample
      0
    end

    def sample = File.read(SAMPLE).gsub(SAMPLE_FOLDER, __dir__)

    def write_report
      raise Failed, "usage: talk [--html file.html] < report.md (talk --help)" unless report_arguments? && !@input.tty?
      inbox = open_inbox
      report = Report.new(@input.read, work_names: inbox.work_names).to_h
      page = Page.new(title: report["title"], body: report["body"], html_file: @args[1], questions: report["questions"]).render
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
