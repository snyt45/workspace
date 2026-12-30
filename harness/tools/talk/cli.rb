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
      talk - write one report (and its question) to the report window of this herdr space
      usage: talk < report.md       prints the written report
             talk --html file.html < report.md
                                    puts file.html above the Markdown of report.md on the page
             talk --replace < report.md
                                    writes the new report, then removes the newest earlier report of the same work
                                    with its page and .md. --replace can be used with --html in either order.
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
      A report with an unanswered question is never removed, except that --replace removes the newest earlier report of the work even if it has unanswered questions (questions left only in that earlier report are removed with it; write them again in the fixed report).
      The first line must be "# title".
      The next line (blank lines may come between) says which work the report is about. One report is about one work.
        新しい作業: name     starts a work. name is 1-#{WorkLine::NAME_WIDTH} wide, counted like a question title
        作業: name           a report of a work that is already here (this also reopens a finished one)
        作業: name、終了     the last report of the work (新しい作業: name、終了 starts and ends a work in one report)
      A report without this line is refused. An older report in the space that has no work name goes by its title.
      --replace: 同じ作業の、書く前に一番新しかった報告を、書いた後に消して置き換える。
        作業の名前は、報告の「作業: 名前」の行で決める。「新しい作業:」で始めた報告を直す時は、行を「作業: 名前」に変える。
        --html とは、どちらの順に書いてもよい。新しい報告を書けなかった時は、前の報告を残す。
        消すのは前の報告1件だけ。もっと古い報告の答えていない質問には触らない。
        断る条件（何も書かない）:
          前の報告に返事かコメントがある（返事があります、コメントがあります。--replace を付けずに書いてください）
          同じ作業の前の報告が無い（今ある作業の名前を新しい順に並べて断る）
        新しい報告を書いている間に、前の報告へ返事かコメントが届いた時は、前の報告を残し、残した事と前の報告の場所を標準エラーに出す。
      "## #{Report::QUESTION}" must be the last heading. Under it, write one "### title" block. A report has one question at most.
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

      確認の質問（「#{Confirmation::MARK}:」の行がある物）。気をつける事は無くてよい。字数の上限は無く、1つの欄は1行で、一覧は本文に書く。見本は一番最後に出る。

      どちらにも #{Question::META.keys.map { "\"#{it}: \"" }.join(" と ")} を書ける（無くてよい）。
      Widths, a half-width character counting 0.5: title 1-#{Question::TITLE_WIDTH}, answer #{Question::ANSWER_WIDTH}; 2 or 3 answers, or none.

      断る条件（何も書かない）:
        確認の質問に、答えると変わる事・放っておくと・推す理由・2〜3個の答えのどれかが無い
        確認の質問に、欄の名前の無い文、答えの後ろの結果、案を選ぶ質問の欄がある
        質問が2つ以上ある
        案を選ぶ質問に、例・答えごとの結果・推す理由・前の決定・根拠のどれかが無い
        根拠に、見つからないファイルかコミットがある（見つからない場所を全部書き、今いるフォルダ、そのリポジトリの一番上、絶対パス、~/ で探す）
        根拠の行の番号が、ファイルの行の数を超えている（場所とファイルの行の数を書く）
        「推し: 未確認。」の後が空、または「推す理由:」と両方ある
        案を選ぶ質問に、欄の名前の無い文の行がある（「例:」か本文へ移す）
        字数か答えの数が上の決まりを超える、答えが #{Question::VAGUE_ANSWERS.join(" ")} のどれか、同じ答えがある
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
      file.html is only the content: no <!doctype>, <head> or colors of the page. It is put on a dark page at most #{Page::WIDTH}px wide
      with #{Page::FONT} and styled headings, tables and code. Colors: #{Page::COLORS}.
      Code is colored when its language is written: ```ruby in report.md, <pre><code class="language-ruby"> in file.html.
      Languages: ruby erb javascript typescript tsx json yaml sh sql html css diff lua terraform (or rb js ts yml bash zsh tf).
      In file.html, write < and & inside such code as &lt; and &amp;.
      Scripts and CSS in file.html work, so things can be clicked and can move.
      Outside files and the network do not work: the page loads nothing from them. Escape closes the page.
      Parts in file.html (use them before writing colors or spacing of your own):
        <table class="bars" data-good="less|more">
              rows of before and after numbers: the 2nd column is before, the 3rd is after.
              <table class="bars" data-good="less"><caption>検査の時間</caption>
              <tr><th></th><th>前</th><th>後</th></tr><tr><td>talk</td><td>67秒</td><td>18秒</td></tr></table>
              talk draws two bars per row and the written numbers, with bar lengths in the ratio to the largest
              number of the table. data-good="less" makes an after number larger than its before red,
              data-good="more" makes an after number smaller than its before red, and the other after bars and
              numbers green. The caption is the box title and the header texts are the legend. Each of the two
              cells starts with a number (commas and decimals allowed, and the unit after it has no digits);
              the unit must be the same in the table. A missing or other data-good, an unreadable cell and
              mixed units are refused.
        <p class="conclusion">...</p>      a box for the conclusion
        <div class="warn">...</div>         a box for a warning, in a different color from conclusion
        <details class="code"><summary>title</summary>path:20-30</details>
              closed by default; opening shows the place and the colored code with 3 lines before and after.
              With <pre> inside instead of a place, the written code is shown without reading a file.
              A place without a line number (:12 or :12-30), a missing file and a line past the end of the
              file are refused.
      A sample of file.html, one of report.md, then one of a confirmation question follow.
    TEXT

    SAMPLE = File.join(__dir__, "sample.md")
    HTML_SAMPLE = File.join(__dir__, "sample.html")
    CONFIRM_SAMPLE = File.join(__dir__, "sample_confirm.md")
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
      puts USAGE, "", File.read(HTML_SAMPLE), "", sample, "", File.read(CONFIRM_SAMPLE)
      0
    end

    def sample = File.read(SAMPLE).gsub(SAMPLE_FOLDER, __dir__)

    WriteOptions = Data.define(:html_file, :replace)

    def write_report
      options = write_options
      raise Failed, "usage: talk [--replace] [--html file.html] < report.md (talk --help)" unless options && !@input.tty?
      inbox = open_inbox
      report = Report.new(@input.read, work_names: inbox.work_names).to_h
      page = Page.new(title: report["title"], body: report["body"], html_file: options.html_file, questions: report["questions"]).render
      text = ReportText.new(report, html_markdown: page.source_markdown).to_s
      written = inbox.write(report, page: page.html, text:, replace: options.replace)
      warn "talk: #{written.notice}" if written.notice
      puts written.path
    end

    def write_options
      html_file = nil
      replace = false
      args = @args.dup
      until args.empty?
        case args.shift
        when "--replace"
          return if replace
          replace = true
        when "--html"
          return if html_file || args.empty?
          html_file = args.shift
        else
          return
        end
      end
      WriteOptions.new(html_file:, replace:)
    end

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
