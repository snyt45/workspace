require_relative "browser"
require_relative "choice"
require_relative "failed"
require_relative "from_reply"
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
      talk - 報告と質問を、この herdr space の報告の窓に書く
      usage:
        talk < report.md               報告を書き、パスを出す
        talk --from-reply < report.md  返事の報告を、同じ作業の一番新しい報告と比べて書く（前が HTML で返事が無ければ何も書かない）
        talk --html file.html < report.md   画面の Markdown の上に file.html を載せる
        talk --replace < report.md     書いた後、同じ作業の一番新しい前の報告を消す（前の報告にだけある未回答の質問も消えるので、要る質問は書き直す）
        talk print                     一番新しい報告の .md を出す
        talk show report.json [--question n]  この端末でページを閉じるまで出す
        talk turn report.json [--question n]  show で出しているページを替える
        talk answered --topic name "text"  未回答の質問がある作業の全報告に text を返事として書く
        talk --help                    この説明と見本を出す

      報告: 1行目「# 題」。次の行に「新しい作業: 名前」か「作業: 名前」（名前は幅12まで。「、終了」で終える）。あと本文。半角は0.5字。
      「## 質問」は最後の見出し。下に「### 題」（幅16まで）を1つ。欄は1行に1つ、同じ欄を2度書かない、空にしない。名前の無い文は書かない。質問にコードの囲みは書かない。
      案を選ぶ質問: 例: 今の事実、- 答え: 選ぶとどうなるか（答えは2〜3個か0個、幅12まで）、推す理由: 推す理由（幅60まで）か推し: 未確認。何が分かれば決まるか、前の決定: 決めた事か「無し」、根拠: ファイルを「、」で区切る（:12 か :12-30 と「（文）」を付けてよい）。
      別の作業場所のファイルは、絶対パスか ~/ で書く。
      確認の質問: 困っている事:（この行があれば確認の質問）、答えると変わる事:、放っておくと:、推す理由:、- 答え を2〜3個。気をつける事: は任意。
      「推す理由:」がある時は答えの先頭がリードの案。どちらにも 待つ間: を書ける。質問は書いた報告にだけ残る。
      本文の先頭列が「場所」の表: 行の番号（:12 など）のあるファイルの場所を書くと読む順の開閉になる。talk print は書いた表のまま出す。
      file.html: Markdown の上に置く断片。スクリプトと CSS は動き、外のファイルとネットワークは読まない。コードの色は ```ruby か <pre><code class="language-ruby">。部品:
        <p class="conclusion">結論</p>
        <div class="warn">注意</div>
        <table class="bars" data-good="less"><caption>題</caption>
        <tr><th></th><th>前</th><th>後</th></tr><tr><td>行</td><td>67秒</td><td>18秒</td></tr></table>
        （2列目が前、3列目が後。数と共通の単位。data-good="less" は後が大きいと赤、"more" は小さいと赤）
        <details class="code"><summary>題</summary>path.rb:20-30</details>
        （閉じて出る。開くと場所と前後3行の色付きコード。<pre> を中に書くとファイルを読まずそのコードを出す）
      見本: 報告、確認の質問の順。
    TEXT

    SAMPLE = File.join(__dir__, "sample.md")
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
      in ["--from-reply"] then write_from_reply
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
      puts USAGE, "", sample, "", File.read(CONFIRM_SAMPLE)
      0
    end

    def sample = File.read(SAMPLE).gsub(SAMPLE_FOLDER, __dir__)

    WriteOptions = Data.define(:html_file, :replace)

    def write_report
      options = write_options
      raise Failed, "usage: talk [--replace] [--html file.html] < report.md (talk --help)" unless options && !@input.tty?
      inbox = open_inbox
      report = Report.new(@input.read, work_names: inbox.work_names).to_h
      write_inbox(inbox, report, html_file: options.html_file, replace: options.replace)
    end

    def write_from_reply
      raise Failed, "usage: talk --from-reply < report.md (talk --help)" if @input.tty?
      inbox = open_inbox
      result = FromReply.new(@input.read, inbox:).call
      write_inbox(inbox, result.report, html_file: nil, replace: result.replace) if result
    end

    def write_inbox(inbox, report, html_file:, replace:)
      report = report.merge("html" => !html_file.nil?)
      page = Page.new(title: report["title"], body: report["body"], html_file:, questions: report["questions"]).render
      text = ReportText.new(report, html_markdown: page.source_markdown).to_s
      written = inbox.write(report, page: page.html, text:, replace:)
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
