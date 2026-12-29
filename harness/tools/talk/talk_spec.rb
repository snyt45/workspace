require "cgi/escape"
require "socket"
require "time"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  let(:root) { sandbox.folder("talk") }
  let(:inbox) { File.join(root, "dots") }
  let(:talk_bin) { File.join(Sandbox::DOTFILES, "harness/tools/talk/talk") }
  let(:asking) { "# 相談\n\n## 質問\n全部残しますか？\n" }

  before do
    sandbox.fake_command("hc", replies: {
      "get T-lead" => JSON.generate("labels" => { "herdr.space" => "sp1" }),
      "get T-bare" => JSON.generate("labels" => {}),
      "get T-gone" => JSON.generate("labels" => { "herdr.space" => "sp9" }),
    })
    sandbox.fake_command("herdr-app", replies: { "ls" => JSON.generate("spaces" => [{ "id" => "sp1", "name" => "dots" }]) })
    FileUtils.mkdir_p(inbox)
  end

  def talk(markdown, *args, terminal: "T-lead", env: {}, fill: true)
    markdown = with_test_work_line(markdown) if fill
    sandbox.run([talk_bin, *args], env: { "TALK_ROOT" => root, "HC_TERMINAL_ID" => terminal, **env }, input: markdown)
  end

  def with_test_work_line(markdown)
    title, second, *rest = markdown.lines
    return markdown unless title.to_s.match?(/\A# \S.*\n/)
    started = File.directory?(inbox) && reports.any? { it["topic"] == "試し" }
    [title, "#{'新しい' unless started}作業: 試し\n", (second unless second.to_s.strip.empty?), *rest].join
  end

  def markdown(*lines) = lines.map { "#{it}\n" }.join

  def report_names = Dir.children(inbox).grep(/\A\d{8}-\d{6}\.json\z/).sort
  def reports = report_names.map { JSON.parse(File.read(File.join(inbox, it))) }

  def written(markdown)
    result = talk(markdown)
    expect(result.stderr).to eq ""
    JSON.parse(File.read(result.stdout.chomp))
  end

  def refused(markdown, args: [], **options)
    result = talk(markdown, *args, **options)
    expect(result.exit_code).to eq 1
    expect(result.stdout).to eq ""
    expect(Dir.glob("**/*.json", base: root)).to eq []
    result.stderr
  end

  def question(text, due: nil, meanwhile: nil, from: nil) = { "text" => text, "due" => due, "meanwhile" => meanwhile, "from" => from }

  def old_report(number, questions: [], replies: nil, work: nil, title: "古い#{number}")
    name = format("20200101-%06d", number)
    fields = { "title" => title, "topic" => work, "image" => { "file" => "#{name}.png" }, "questions" => questions }.compact
    File.write(File.join(inbox, "#{name}.json"), JSON.generate(fields))
    File.write(File.join(inbox, "#{name}.replies.json"), JSON.generate(replies)) if replies
    name
  end

  requirement "標準入力で Markdown を渡すと、talk は、打った端末の space の置き場に報告を1件書き、パスを出す" do
    it "space の名前のフォルダに、日時の名前のファイルを1つ書き、題と時刻を入れる" do
      result = talk("# 直しの報告\n")
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      expect(result.stdout).to eq "#{inbox}/#{report_names.first}\n"
      expect(Dir.children(inbox).sort).to eq %w[html json md].map { report_names.first.sub("json", it) }
      report = reports.first
      expect(report).to include("title" => "直しの報告", "body" => "", "questions" => [])
      expect(report["at"]).to match(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\+09:00\z/)
      expect(report_names.first).to eq Time.iso8601(report["at"]).strftime("%Y%m%d-%H%M%S.json")
    end
  end

  requirement "space の置き場のフォルダが無い場合、talk は、何も書かず、窓を使わないと伝えて失敗する" do
    it "フォルダを作らずに終わる" do
      Dir.rmdir(inbox)
      expect(refused("# 題\n")).to include("dots", "窓を使わない", inbox)
      expect(File.exist?(inbox)).to be false
    end
  end

  requirement "herdr の外で打たれた場合、talk は、何も書かず、理由を伝えて失敗で終わる" do
    it "端末の番号、端末の space、space の名前のどれが無くても、無い物を伝える" do
      expect(refused("# 題\n", terminal: nil)).to include("HC_TERMINAL_ID")
      expect(refused("# 題\n", terminal: "T-bare")).to include("herdr.space")
      expect(refused("# 題\n", terminal: "T-gone")).to include("sp9")
      sandbox.fake_command("hc", exit_code: 1)
      expect(refused("# 題\n")).to include("hc get")
    end
  end

  requirement "題が無い場合、talk は、何も書かず、足りない物を伝えて失敗で終わる" do
    it "1行目が「# 」で始まらないか、題が空なら断る" do
      ["", "本文だけ\n", "## 見出し\n", "# \n", "\n# 2行目の題\n"].each do |markdown|
        expect(refused(markdown)).to include("1行目", "# 題")
      end
    end
  end

  requirement "「## どこまで進んだか」を、talk は、ほかの見出しと同じ Markdown の本文として書く" do
    it "見出しと印とコードの中の見出しを、順番どおりそのまま残す" do
      lines = [
        "## どこまで進んだか",
        "- [x] 済み: a",
        "",
        "## うまくいかなかったこと",
        "",
        "```md",
        "## 質問",
        "```",
        "",
        "## 次",
        "    字下げ",
      ]
      report = written(markdown("# 題", "", *lines))
      expect(report["body"]).to eq lines.join("\n")
      expect(report["questions"]).to eq []
    end
  end

  requirement "「## 質問」に質問の文が1行ある場合、talk は、質問を1つ書く" do
    it "文と、期限と待つ間を分けて書き、無ければ null にする" do
      full = written("# 題\n\n```unscope``` を止めます。\n\n## 質問\n\n誰に見てもらいますか？\n期限: 今日まで\n待つ間: ①を直します。\n")
      expect(full["questions"]).to eq [question("誰に見てもらいますか？", due: "今日まで", meanwhile: "①を直します。")]
      expect(full["body"]).to eq "```unscope``` を止めます。"
      File.delete(*Dir.glob(File.join(inbox, "*.json")))
      expect(written(asking)["questions"]).to eq [question("全部残しますか？")]
    end
  end

  requirement "「## 質問」に番号の付いた行が並ぶ場合、talk は、番号を外し、1行を1つの質問として順番どおりに書く" do
    it "番号を外して、書いた順に並べる" do
      report = written("# 題\n## 質問\n1. 残しますか？\n2. 誰が見ますか？\n10. いつ出しますか？\n")
      expect(report["questions"]).to eq ["残しますか？", "誰が見ますか？", "いつ出しますか？"].map { question(it) }
    end
  end

  requirement "「## 質問」に期限か待つ間に進める事がある場合、talk は、同じ報告に書かれた質問の全部に、同じ期限と待つ間に進める事を付ける" do
    it "番号の付いた質問の全部に付ける" do
      report = written("# 題\n## 質問\n1. 残しますか？\n2. 誰が見ますか？\n期限: 今日\n待つ間: ①を直します。\n")
      expect(report["questions"]).to eq ["残しますか？", "誰が見ますか？"].map { question(it, due: "今日", meanwhile: "①を直します。") }
    end
  end

  requirement "質問の文が無いか知らない形の行がある場合、talk は、何も書かず、直す行を伝えて失敗する" do
    it "質問の文が無ければ、質問の文が無いと伝える" do
      ["# 題\n## 質問\n", "# 題\n## 質問\n期限: 今日\n"].each do |markdown|
        expect(refused(markdown)).to include("質問の文")
      end
    end

    it "番号の無い2行目、空の期限、2つ目の期限は、行の番号と中身を伝える" do
      ["もう1つの質問？", "期限:", "期限: 明日"].each do |line|
        expect(refused("# 題\n## 質問\n残しますか？\n期限: 今日\n#{line}\n")).to include("行目", line)
      end
    end

    it "番号の並びの中の番号の無い行と、番号だけの行は断る" do
      ["続きの文", "2. "].each do |line|
        expect(refused("# 題\n## 質問\n1. 残しますか？\n#{line}\n")).to include("5行目", line)
      end
      expect(refused("# 題\n## 質問\n残しますか？\n1. 見ますか？\n")).to include("4行目", "残しますか？")
    end
  end

  requirement "質問が最後の見出しでない場合、talk は、何も書かず、最後に置くよう伝えて失敗する" do
    it "質問の後に見出しがあれば断る" do
      expect(refused("#{asking}\n## 次\n続き\n")).to include("最後")
    end
  end

  def replies_of(name)
    file = File.join(inbox, "#{name}.replies.json")
    File.exist?(file) ? JSON.parse(File.read(file)) : nil
  end

  def reply_file(name) = File.join(inbox, "#{name}.replies.json")
  def contents = Dir.children(inbox).sort.to_h { [it, File.read(File.join(inbox, it))] }
  def answered(work, answer) = talk("", "answered", "--topic", work, answer)

  def refused_answer(*args)
    before = contents
    result = talk("", "answered", *args)
    expect([result.exit_code, result.stdout]).to eq [1, ""]
    expect(contents).to eq before
    result.stderr
  end

  requirement "前の報告に答えていない質問があっても、talk は、新しい報告に写さない" do
    it "返事が無い時も、一部だけ答えた時も、新しい質問だけを書き、前の報告は変えない" do
      [nil, [{ "text" => "x", "open" => [2] }]].each do |replies|
        old_report(0, questions: [question("一"), question("二")], replies:)
        before = contents
        expect(written(asking)["questions"]).to eq [question("全部残しますか？")]
        expect(written("# 次\n")["questions"]).to eq []
        expect(contents.slice(*before.keys)).to eq before
        File.delete(*Dir.glob(File.join(inbox, "*")))
      end
    end
  end

  requirement "talk answered --topic に作業の名前と文を渡すと、talk は、作業の報告のうち、答えていない質問のある報告の全部に、文を返事として書く" do
    it "返事の無い報告と一部だけ答えた報告に text と at を足し、ほかの作業と質問の残っていない報告には書かない" do
      first = old_report(0, work: "色付け", questions: [question("一")])
      part = old_report(1, work: "色付け", questions: [question("二"), question("三")], replies: [{ "text" => "窓から", "open" => [2] }])
      closed = old_report(2, work: "色付け", questions: [question("四")], replies: [{ "text" => "済み" }])
      other = old_report(3, work: "窓", questions: [question("五")])
      none = old_report(4, work: "色付け")
      expect(answered("色付け", "全部残す").exit_code).to eq 0
      expect(replies_of(first).map { it.values_at("text") }).to eq [["全部残す"]]
      expect(replies_of(first).first.keys).to eq %w[text at]
      expect(Time.iso8601(replies_of(first).first["at"]).utc_offset).to eq 9 * 3600
      expect(replies_of(part).map { it["text"] }).to eq ["窓から", "全部残す"]
      expect([replies_of(closed).size, replies_of(other), replies_of(none)]).to eq [1, nil, nil]
      expect(Dir.children(inbox).grep(/tmp/)).to eq []
    end

    it "返事を書く直前に窓の返事ができても、窓の返事を残して足す" do
      name = old_report(0, work: "色付け", questions: [question("一"), question("二")])
      stub = sandbox.write("window.rb", <<~RUBY)
        File.singleton_class.prepend(Module.new do
          def write(path, *args)
            window = #{reply_file(name).inspect}
            super(window, '[{"text":"窓から","open":[2]}]') if path.end_with?(".tmp") && !File.exist?(window)
            super
          end
        end)
      RUBY
      result = talk("", "answered", "--topic", "色付け", "端末で", env: { "RUBYOPT" => "-r#{stub}" })
      expect(result.stderr).to eq ""
      expect(replies_of(name).map { it["text"] }).to eq ["窓から", "端末で"]
    end
  end

  requirement "返事を書くと、talk は、answered で、書いた返事のファイルの場所を1行に1つ出す" do
    it "書いた2つの場所だけを出す" do
      names = [0, 1].map { old_report(it, work: "色付け", questions: [question("一")]) }
      result = answered("色付け", "残す")
      expect([result.stdout, result.stderr]).to eq [names.map { "#{reply_file(it)}\n" }.join, ""]
    end
  end

  let(:usage) { 'usage: talk answered --topic 作業の名前 "text" (talk --help)' }

  requirement "--topic が無い場合、talk は、answered で、何も書かず、答えていない質問のある作業の名前を新しい順に並べて断る" do
    it "質問の残っていない作業は並べない" do
      old_report(0, work: "色付け", questions: [question("一")])
      old_report(1, work: "窓", questions: [question("二")])
      old_report(2, work: "一覧", questions: [question("三")], replies: [{ "text" => "済み" }])
      [["残す"], [], [""], ["はい", "いいえ"]].each do |args|
        expect(refused_answer(*args)).to eq(
          "talk: --topic で作業の名前を書いてください\n答えていない質問のある作業（新しい順）:\n- 窓\n- 色付け\n#{usage}\n"), args.inspect
      end
    end

    it "どの作業にも残っていなければ、無いと伝える" do
      expect(refused_answer("残す")).to eq "talk: --topic で作業の名前を書いてください\n答えていない質問のある作業はありません\n#{usage}\n"
    end

    it "--topic があって文が無いか、空白だけか、引数が合わなければ、使い方を伝える" do
      old_report(0, work: "色付け", questions: [question("一")])
      [["--topic"], ["--topic", "色付け"], ["--topic", "色付け", " "], ["残す", "--topic", "色付け"]].each do |args|
        expect(refused_answer(*args)).to include("usage: talk answered --topic"), args.inspect
      end
    end
  end

  requirement "--topic の名前が今ある報告に無い場合、talk は、answered で、何も書かず、今ある作業の名前を新しい順に並べて断る" do
    it "質問の無い作業も並べる" do
      old_report(0, work: "色付け", questions: [question("一")])
      old_report(1, work: "窓")
      expect(refused_answer("--topic", "色ずけ", "残す")).to eq "talk: 作業「色ずけ」はありません\n今ある作業（新しい順）:\n- 窓\n- 色付け\n"
    end
  end

  requirement "作業に答えていない質問が無い場合、talk は、answered で、何も書かず、作業の最後の返事を出して断る" do
    it "報告の順でなく、時刻が一番新しい返事を出す" do
      old_report(0, work: "色付け", questions: [question("一")], replies: [{ "text" => "後で答えた", "at" => "2026-12-02T10:00:00+09:00" }])
      old_report(1, work: "色付け", questions: [question("二")], replies: [{ "text" => "先に答えた", "at" => "2026-12-01T10:00:00+09:00" }])
      expect(refused_answer("--topic", "色付け", "残す")).to eq "talk: 作業「色付け」に、答えていない質問はありません。最後の返事: 後で答えた\n"
    end

    it "質問を一度も聞いていない作業は、返事も無いと伝える" do
      old_report(0, work: "色付け")
      expect(refused_answer("--topic", "色付け", "残す")).to eq "talk: 作業「色付け」に、答えていない質問はありません。返事もありません\n"
    end
  end

  requirement "topic の無い報告の質問を、talk は、answered で、報告の題を作業の名前として扱う" do
    it "題を渡すと返事を書く" do
      name = old_report(0, title: "`talk` の直し", questions: [question("一")])
      expect(answered("talk の直し", "残す").stdout).to eq "#{reply_file(name)}\n"
    end
  end

  requirement "前の報告から写された質問（from のある質問）を、talk は、答えていない質問に数えない" do
    it "写しだけの報告には返事を書かず、写しの番号だけが open の報告にも書かない" do
      old_report(0, work: "色付け", questions: [question("写し", from: "20190101-000000")])
      old_report(1, work: "色付け", questions: [question("一"), question("写し", from: "20190101-000000")], replies: [{ "text" => "窓から", "open" => [2] }])
      expect(refused_answer("--topic", "色付け", "残す")).to include("答えていない質問はありません")
      expect(refused_answer("残す")).to include("答えていない質問のある作業はありません")
    end
  end

  requirement "報告が30件を超えると、talk は、答えていない質問の無い報告を古い順に、30件になるまで消す" do
    it "古くても質問の残る報告は飛ばし、超えた数だけ消す" do
      names = (0...31).map { old_report(it, questions: it.zero? ? [question("一")] : []) }
      written("# 次\n")
      expect(report_names.size).to eq 30
      expect(report_names.first(2)).to eq ["#{names[0]}.json", "#{names[3]}.json"]
    end
  end

  requirement "答えていない質問のある報告だけで30件を超える場合、talk は、答えていない質問のある報告を消さずに残す" do
    it "30件を超えたまま残す" do
      (0...31).each { old_report(it, questions: [question("一")]) }
      written(asking)
      expect(report_names.size).to eq 32
    end
  end

  requirement "書いたばかりの報告を、talk は、答えていない質問が無くても、書いた時の片付けで消さない" do
    it "ほかが全部残る時も、今書いた報告を残す" do
      (0...30).each { old_report(it, questions: [question("一")]) }
      report = written("# 今の報告\n")
      expect(report_names.size).to eq 31
      expect(reports.last).to eq report
    end
  end

  requirement "報告を消すと、talk は、報告の返事・ページ・.md も一緒に消す" do
    it "消した報告の名前のファイルを、前の形の画像も含めて残さない" do
      names = (0...31).map { old_report(it, replies: []) }
      names.each { |name| %w[png html md].each { File.write(File.join(inbox, "#{name}.#{it}"), it) } }
      written("# 次\n")
      expect(Dir.children(inbox).grep(/\A(#{names[0]}|#{names[1]})\./)).to eq []
      expect(Dir.children(inbox).grep(/\A#{names[2]}\./).size).to eq 5
    end
  end

  requirement "同じ秒に2件書かれた場合、talk は、前の報告を上書きしない" do
    it "続けて書いた3件が、別々のファイルに残る" do
      %w[一 二 三].map { |title| Thread.new { talk("# #{title}\n新しい作業: #{title}\n", fill: false) } }.each(&:join)
      expect(reports.map { it["title"] }).to contain_exactly("一", "二", "三")
      expect(Dir.children(inbox).size).to eq 9
      expect(reports.map { File.read(File.join(inbox, it["page"]))[%r{<title>(.*)</title>}, 1] }).to eq reports.map { it["title"] }
    end
  end

  def topic(text, why: nil, answers: [], due: nil, meanwhile: nil, from: nil)
    { "text" => text, "why" => why, "answers" => answers, "due" => due, "meanwhile" => meanwhile, "from" => from }
  end

  def asked(*lines) = markdown("# 相談", "", "## 質問", *lines)

  requirement "「## 質問」の下に「### 題」がある場合、talk は、題、材料、答え、期限、待つ間を分けて書く" do
    it "質問ごとに、材料の行をつなぎ、答えを順に並べ、期限と待つ間を直前の質問だけに付ける" do
      report = written(asked("### herdr-mods の push", "4件は動いています。", "", "main へ送ります。", "- 4件を main に push する", "- まだしない",
                             "期限: 今日まで", "待つ間: テストを直します。", "### 設定の保存", "- コミットする", "- 戻す", "- 後で決める"))
      expect(report["questions"]).to eq [
        topic("herdr-mods の push", why: "4件は動いています。main へ送ります。", answers: ["4件を main に push する", "まだしない"], due: "今日まで", meanwhile: "テストを直します。"),
        topic("設定の保存", answers: ["コミットする", "戻す", "後で決める"]),
      ]
      expect(report["questions"].first.keys).to eq %w[text why answers due meanwhile from]
      expect(report["body"]).to eq ""
    end
  end

  requirement "材料の無い質問がある場合、talk は、why を null にして報告を書く" do
    it "答えだけの質問を書く" do
      expect(written(asked("### 保存", "- 保存する", "- 戻す"))["questions"]).to eq [topic("保存", answers: ["保存する", "戻す"])]
    end
  end

  requirement "答えの無い質問がある場合、talk は、answers を空の並びにして報告を書く" do
    it "材料だけの質問と、題だけの質問を書く" do
      expect(written(asked("### 名前", "何にしますか。", "### 色"))["questions"]).to eq [topic("名前", why: "何にしますか。"), topic("色")]
    end
  end

  requirement "題・材料・答えにバッククォートがある場合、talk は、バッククォートを外して JSON に書く" do
    it "3つの所から外して、外した後の字数で数える" do
      report = written(asked("### `abcdefgh`の`push`", "`main` へ送ります。", "- `push` する", "- まだしない"))
      expect(report["questions"]).to eq [topic("abcdefghのpush", why: "main へ送ります。", answers: ["push する", "まだしない"])]
    end
  end

  requirement "1行の質問の形の報告を渡されると、talk は、why と answers を付けずに、今と同じ JSON を書く" do
    it "text、due、meanwhile、from だけを書き、バッククォートも残す" do
      questions = written(asked("1. `main` に送りますか？", "2. 残しますか？", "期限: 今日"))["questions"]
      expect(questions).to eq [question("`main` に送りますか？", due: "今日"), question("残しますか？", due: "今日")]
      expect(questions.first.keys).to eq %w[text due meanwhile from]
    end
  end

  requirement "「### 題」の形と1行の質問の形が混ざる場合、talk は、行の番号とそろえる形を伝えて断る" do
    it "「### 」の前の行と、「### 」の下の番号の行を、行の番号で断る" do
      { ["残しますか？", "### 保存"] => 4, ["1. 残しますか？", "### 保存"] => 4, ["期限: 今日", "### 保存"] => 4,
        ["### 保存", "1. 残しますか？"] => 5 }.each do |lines, number|
        expect(refused(asked(*lines))).to eq "talk: 「## 質問」は、「### 題」の形か1行の質問の形の、どちらかにそろえてください（#{number}行目）\n"
      end
    end
  end

  requirement "「### 題」の質問が決まりに反する場合、talk は、行か題と直し方を出して断り、上限までは通す" do
    it "字数は半角を0.5字と数え、断る入力の全部と、通る入力を見る" do
      title_error = ->(title) { "talk: 質問の題は1〜16字にしてください（4行目: #{title}）\n" }
      why_error = ->(size) { "talk: 質問の材料は60字までにしてください（保存: 今#{size}字）。残りは本文に書いてください\n" }
      count_error = "talk: 答えは2〜3個にするか、書かないでください（保存）\n"
      table = [
        *{ "###" => "", "### " => "", "### ``" => "", "### #{'あ' * 17}" => "あ" * 17, "### #{'a' * 33}" => "a" * 33 }
          .map { |line, title| [[line], title_error.(title)] },
        [["### 保存", "### `保存`"], "talk: 同じ題の質問があります（5行目: 保存）\n"],
        [["### 保存", "あ" * 40, "い" * 20, "a"], why_error.("60.5")],
        [["### 保存", "あ" * 61], why_error.("61")],
        [["### 保存", "- 一"], count_error],
        [["### 保存", "- 一", "- 二", "- 三", "- 四"], count_error],
        [["### 保存", "- #{'あ' * 13}", "- 戻す"], "talk: 答えは12字までにしてください（5行目: #{'あ' * 13}）\n"],
        *%w[ok OK はい いいえ yes Yes no NO `ok`].map do |answer|
          [["### 保存", "- 保存する", "- #{answer}"], "talk: 答えは、する事を名指しにしてください。例「push する」（6行目: #{answer.delete('`')}）\n"]
        end,
        [["### 保存", "- 戻す", "- `戻す`"], "talk: 同じ答えがあります（6行目: 戻す）\n"],
        *[["```"], ["~~~"], ["- "], ["期限:"], ["待つ間:"], ["期限: 今日", "期限: 明日"], ["待つ間: a", "待つ間: b"]].map do |lines|
          [["### 保存", *lines], "talk: 「## 質問」の#{4 + lines.size}行目を直してください: #{lines.last}\n"]
        end,
      ]
      table.each { |lines, message| expect(refused(asked(*lines))).to eq(message), lines.join(" / ") }

      title = "#{'あ' * 15}ｱa"
      accepted = [
        [["### #{title}"], ->(questions) { questions }, [topic(title)]],
        [["### 保存", "あ" * 59, "aa"], ->(questions) { questions.first["why"] }, "#{'あ' * 59}aa"],
        [["### 保存", "- #{'あ' * 11}aa", "- 戻す"], ->(questions) { questions.first["answers"].size }, 2],
        [["### a", "- 戻す", "- 残す", "### b", "- 戻す", "- 残す"], ->(questions) { questions.size }, 2],
      ]
      accepted.each do |lines, pick, expected|
        expect(pick.(written(asked(*lines))["questions"])).to eq(expected), lines.join(" / ")
        File.delete(*Dir.glob(File.join(inbox, "*.json")))
      end
    end
  end

  requirement "--help を渡すと、talk は、talk answered --topic の書き方と、質問が聞いた報告に残る事を出す" do
    it "見本をそのまま渡すと、本文と質問のそろった報告になる" do
      help = talk("", "--help")
      expect(help.exit_code).to eq 0
      expect(help.stdout).to include("### ", '"1. " numbered lines', 'talk answered --topic name "text"', "stays in the report that asked it")
      old_report(0, questions: [question("残しますか？")])
      %w[-h --help].each { expect(talk("", "answered", it).stdout).to eq help.stdout }
      expect(Dir.children(inbox).grep(/replies/)).to eq []
      File.delete(*Dir.glob(File.join(inbox, "*.json")))
      expect(help.stdout).to include("talk --html file.html", "--fg --bg", "--acc", "<table>")
      expect(help.stdout).to include("Code is colored", "```diff", %(<pre><code class="language-ruby">def))
      expect(help.stdout).to include("at most 824px wide", "Hiragino Sans 15px", "can be clicked and can move", "Outside files and the network do not work")
      report = written(help.stdout[/^# .*/m])
      expect(report["body"]).not_to be_empty
      expect(report["questions"].size).to eq 2
      expect(report["questions"].map { it.values_at("text", "why", "due", "meanwhile") }.flatten).to all(be_a(String))
      expect(report["questions"].map { it["answers"].size }).to all(be_between(2, 3))
    end
  end

  def html(content)
    file = sandbox.path("report.html")
    File.write(file, content)
    file
  end

  requirement "--html を付けて報告を書くと、talk は、Chrome を起こさず、image の無い報告の JSON とページだけを残す" do
    it "Chrome の無い Mac と同じ、Chrome を読むことも起こすこともできない状態で、JSON とページの2つを書く" do
      app = chrome_app[/.*?\.app/]
      without_chrome = ["/usr/bin/sandbox-exec", "-p", %((version 1)(allow default)(deny file* process-exec* (subpath "#{app}")))]
      expect(sandbox.run([*without_chrome, "/bin/test", "-e", chrome_app]).exit_code).to eq 1
      result = sandbox.run([*without_chrome, talk_bin, "--html", html("<p>中身</p>")],
                           env: { "TALK_ROOT" => root, "HC_TERMINAL_ID" => "T-lead" }, input: "# 題\n新しい作業: 試し\n")
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      name = report_names.first.delete_suffix(".json")
      expect(Dir.children(inbox).sort).to eq ["#{name}.html", "#{name}.json", "#{name}.md"]
      expect(reports.first.keys).to eq %w[title topic at body questions page]
    end
  end

  def page = File.read(File.join(inbox, reports.last["page"]))

  def chrome_app = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

  def dom_of(html)
    file = sandbox.write("probe.html", html)
    dom = sandbox.run([chrome_app, "--headless=new", "--user-data-dir=#{sandbox.folder('profile')}", "--no-first-run", "--use-mock-keychain",
                       "--dump-dom", "file://#{file}"]).stdout
    expect(dom).to include("</html>")
    dom
  end

  def with_html(content) = talk("# 題\n\n本文の段落\n", "--html", html(content))

  requirement "報告を書くと、talk は、報告の隣に同じ名前のページを1つ残し、JSON の page にページのファイル名を書く" do
    it "題を入れ、質問は入れない" do
      written(asking)
      expect(reports.first["page"]).to eq report_names.first.sub("json", "html")
      expect(page).to include("<title>相談</title>")
      expect(page).not_to include("全部残しますか？")
    end
  end

  requirement "--html を付けると、talk は、ページの上に HTML の中身を、下に Markdown の本文を置く" do
    it "HTML の中身を、本文より前にそのまま置く" do
      content = %(<p onclick="go()">中身</p><script>const go = () => "{{body}}"</script>)
      expect(with_html(content).exit_code).to eq 0
      expect(page.index(content)).to be < page.index("本文の段落")
    end
  end

  requirement "--html の HTML に閉じ忘れがある場合も、talk は、下に Markdown の本文が見えるページを残す" do
    it "本物の Chrome で、閉じ忘れたコメントや要素の後ろに、本文の段落がある" do
      ["<p>a</p><!-- memo", "<style>p{color:red}", "<script>let a = 1", "<textarea>x"].each do |content|
        expect(with_html(content).exit_code).to eq 0
        expect(dom_of(page)).to match(%r{<div class="talk-body">\s*<p>本文の段落</p>})
      end
    end
  end

  requirement "--html を付けない場合、talk は、ページに Markdown の本文を見出し・表・コード・箇条書き・リンクの形で置く" do
    it "それぞれの要素にする" do
      written(markdown("# 題", "## 見出し", "", "| a |", "|---|", "| b |", "", "```", "x < y", "```", "", "- 項目", "", "[先](https://example.com/)"))
      expect(page).to include("<h2>見出し</h2>", "<td>b</td>", "<pre><code>x &lt; y\n</code></pre>", "<li>項目</li>", '<a href="https://example.com/">先</a>')
    end
  end

  requirement "HTML が手元の画像を読んでいる場合、talk は、画像をページの中に埋め込む" do
    it "img、srcset、CSS の url()、SVG の image、video の poster の画像を data: にし、data: と # はそのままにする" do
      sandbox.write("絵 1.png", "PNG")
      sandbox.write("b.svg", "SVG")
      content = <<~HTML
        <img src="%E7%B5%B5%201.png"><img src='絵 1.png?v=2' srcset="絵%201.png 1x, data:image/png;base64,AA== 2x">
        <style>.a{background:url(絵%201.png)}.b{fill:url(#grad)}/* url(none.png) */</style>
        <div style="background:url(&quot;b.svg#i&quot;)"></div><svg><image href=b.svg /><feImage xlink:href="b.svg" /></svg><video poster="#{sandbox.path('b.svg')}"></video>
        <script>const tag = '<img src="none.png">'</script><a href="other.md">次</a><!-- <img src="none.png"> -->
      HTML
      expect(with_html(content).stderr).to eq ""
      png = "data:image/png;base64,UE5H"
      svg = "data:image/svg+xml;base64,U1ZH"
      expect(page).to include(%(<img src="#{png}"><img src="#{png}" srcset="#{png} 1x, data:image/png;base64,AA== 2x">))
      expect(page).to include(%(.a{background:url("#{png}")}.b{fill:url(#grad)}/* url(none.png) */))
      expect(page).to include(%(style="background:url(&quot;#{svg}#i&quot;)"), %(<image href="#{svg}" /><feImage xlink:href="#{svg}" />), %(<video poster="#{svg}">))
      expect(page).to include(%(const tag = '<img src="none.png">'), %(<a href="other.md">), %(<!-- <img src="none.png"> -->))
    end
  end

  requirement "HTML が読む手元の画像が無い場合、talk は、無い画像の名前を出し、何も書かずに失敗で終わる" do
    it "どの書き方の画像でも、名前を出して断る" do
      ['<img src="none.png">', '<img srcset="none.png 2x">', "<style>a{background:url('none.png')}</style>"].each do |content|
        expect(refused("# 題\n", args: ["--html", html(content)])).to include("画像がありません", "none.png")
      end
      expect(Dir.children(inbox)).to eq []
    end
  end

  requirement "HTML が外を読む場合も、talk は、ページの外のファイルとネットワークを読まないページを残す" do
    it "本物の Chrome で開いても、手元のスクリプトは動かず、ネットワークにはつながない" do
      server = TCPServer.new("127.0.0.1", 0)
      outside = sandbox.write("outside.js", "document.body.dataset.read = 'yes'")
      url = "http://127.0.0.1:#{server.addr[1]}/a.png"
      expect(with_html(%(<script src="#{outside}"></script><img src="#{url}">)).exit_code).to eq 0
      expect(dom_of(page)).not_to include("data-read")
      expect(server.accept_nonblock(exception: false)).to eq :wait_readable
    ensure
      server&.close
    end
  end

  requirement "ページを開いている間に Escape が押された場合に閉じるよう、talk は、ページに window.close() を呼ぶ処理を入れる" do
    it "本物の Chrome で、Escape を押すと window.close() を呼ぶ" do
      written("# 題\n")
      probe = <<~JS
        <script>
        window.close=()=>{document.body.dataset.closed="yes"};
        addEventListener("load",()=>dispatchEvent(new KeyboardEvent("keydown",{key:"Escape"})));
        </script></body>
      JS
      expect(dom_of(page.sub("</body>", probe))).to include('data-closed="yes"')
    end
  end

  def code_blocks = page.scan(%r{<pre><code[^>]*>(.*?)</code></pre>}m).flatten
  def colored(kind, text) = %(<span style="color:var(--code-token-#{kind})">#{text}</span>)
  def text_of(block) = CGI.unescapeHTML(block.gsub(%r{</?span[^>]*>}, ""))
  def fenced(language, code) = "```#{language}\n#{code}```\n"

  def blocks_of(markdown)
    written("# 題\n\n#{markdown}")
    code_blocks
  end

  requirement "報告の Markdown に、言語を書いたコードの欄がある場合、talk は、キーワード・文字列・コメント・数・関数の名前を色で分けてページに書く" do
    it "それぞれに別の色の変数を付け、色の値は style.css が持つ" do
      block = blocks_of(fenced("ruby", "# memo\ndef total = 12 + \"a\".size\n")).first
      expect(block).to include(colored("comment", "# memo"), colored("keyword", "def"), colored("function", "total"), colored("constant", "12"))
      expect(block).to include(colored("string-expression", "&quot;a&quot;"))
      used = block.scan(/var\((--code-[\w-]+)\)/).flatten.uniq
      expect(used - page.scan(/(--code-[\w-]+):/).flatten).to eq []
    end
  end

  requirement "HTML に class=\"language-…\" のコードがある場合、talk は、Markdown の欄と同じ色を付ける" do
    it "文字の参照を戻してから色を付け、ほかの pre と、script とコメントの中は触らない" do
      code = "a = '<b>' && nil # &\n"
      block = blocks_of(fenced("ruby", code)).first
      others = %(<pre>def x</pre><pre><code>def y</code></pre><pre><code class="language-ruby"><b>def</b></code></pre>) +
               %(<script>const s = '<pre><code class="language-ruby">def</code></pre>'</script><!-- <pre><code class="language-ruby">def</code></pre> -->)
      others += %w[xmp title iframe noscript].map { %(<#{it}><pre><code class="language-ruby">def</code></pre></#{it}>) }.join
      content = %(<pre class="x"><code id="y" class='a language-ruby'>#{CGI.escapeHTML(code)}</code></pre>#{others})
      expect(with_html(content).stderr).to eq ""
      expect(page).to include(%(<pre class="x"><code id="y" class='a language-ruby'>#{block}</code></pre>#{others}))
    end
  end

  requirement "言語が diff の場合、talk は、足した行と消した行を違う色で書く" do
    it "足した行は inserted、消した行は deleted の色にする" do
      block = blocks_of(fenced("diff", "-old\n+new\n same\n")).first
      expect(block).to match(/code-token-deleted\)">-old</)
      expect(block).to match(/code-token-inserted\)">\+new</)
      expect(page).to include("--code-token-inserted:var(--ok)", "--code-token-deleted:#f28b7d")
    end
  end

  requirement "ruby・diff・yaml など、色を付けると決めた14の言語のコードに、talk は色を付ける" do
    it "どの言語の欄にも色が付き、文字は元のまま残る" do
      samples = {
        "ruby" => "def a = 1\n", "erb" => "<% if a %>x<% end %>\n", "javascript" => "const a = 1\n", "typescript" => "const a: number = 1\n",
        "tsx" => "const a = <p id=\"x\">b</p>\n", "json" => "{\"a\": 1}\n", "yaml" => "a: 1\n", "sh" => "if true; then echo a; fi\n",
        "sql" => "SELECT 1 FROM t\n", "html" => "<p id=\"x\">a</p>\n", "css" => "p { color: red }\n", "diff" => "+a\n",
        "lua" => "local a = 1\n", "terraform" => "resource \"a\" \"b\" {}\n",
      }
      blocks = blocks_of(samples.map { fenced(_1, _2) }.join("\n"))
      expect(blocks.map { it.include?("var(--code-token-") }).to eq [true] * samples.size
      expect(blocks.map { text_of(it) }).to eq samples.values
    end
  end

  requirement "言語の短い名前（rb、js、ts、yml、bash、zsh、tf）で書かれた場合、talk は、元の言語と同じ色を付ける" do
    it "元の名前の欄と同じ中身にする" do
      { "rb" => "ruby", "js" => "javascript", "ts" => "typescript", "yml" => "yaml", "bash" => "sh", "zsh" => "sh", "tf" => "terraform" }.each do |short, long|
        blocks = blocks_of([short, long].map { fenced(it, "a = \"b\" # 1\n") }.join("\n"))
        expect(blocks.first).to eq blocks.last
        expect(blocks.first).to include("<span")
      end
    end
  end

  requirement "言語を書いていないコードと、知らない言語のコードを、talk は、今までどおり1色で書き、失敗しない" do
    it "span を付けずに、文字だけを置く" do
      markdown = ["", "cobol", "constructor"].map { fenced(it, "def a < 1\n") }.join("\n")
      expect(blocks_of(markdown)).to eq ["def a &lt; 1\n"] * 3
      content = %(<pre><code class="language-cobol">def &amp;lt; a</code></pre>)
      expect(with_html(content).stderr).to eq ""
      expect(page).to include(content)
    end
  end

  requirement "色を付けた後も、talk は、コードの文字を、記号・字下げ・空行まで元と同じに書く" do
    it "Markdown と HTML のどちらも、タグを外して文字の参照を戻すと元に戻る" do
      code = "\n  def a(b = '&amp;')\n\n\t\"<>\" # 日本語  \n  end\n\n"
      expect(text_of(blocks_of(fenced("ruby", code)).first)).to eq code
      expect(with_html(%(<pre><code class="language-ruby">#{CGI.escapeHTML(code)}</code></pre>)).stderr).to eq ""
      expect(text_of(code_blocks.first)).to eq code
      expect(with_html(%(<pre><code class="language-ruby">a &lt b &amp c &#151; && d</code></pre>)).stderr).to eq ""
      expect(text_of(code_blocks.first)).to eq "a < b & c — && d"
    end
  end

  requirement "コードの中に HTML の記号がある場合、talk は、タグでなく文字として書く" do
    it "色を付けたコードの中に、span のほかのタグを作らない" do
      code = "<script>alert(1)</script><img src=x>\n"
      expect(with_html(%(<pre><code class="language-html">#{CGI.escapeHTML(code)}</code></pre>)).stderr).to eq ""
      expect(code_blocks.first.scan(/<[^>]*>/).grep_v(%r{\A</?span})).to eq []
      expect(blocks_of(fenced("js", code)).first.scan(/<[^>]*>/).grep_v(%r{\A</?span})).to eq []
    end
  end

  requirement "色を付ける場合も、talk は、外のファイルと色付けの script をページに持たせない" do
    it "色の無いページと同じ数の script だけを持ち、link と外の URL を持たない" do
      written("# 題\n")
      scripts = page.scan("<script").size
      blocks_of(fenced("ruby", "def a = 1\n"))
      expect(page.scan("<script").size).to eq scripts
      expect(page).not_to match(/<link|@import|url\(|https?:/)
    end
  end

  requirement "色を付ける部品が入っていない場合、talk は、入れるためのコマンドを出して断る" do
    it "部品が markdown-exit だけの置き場の talk を打つと、shiki の名前と mise のコマンドを出す" do
      copy = sandbox.folder("copy/harness/tools")
      %w[talk lib].each { FileUtils.cp_r(File.join(Sandbox::DOTFILES, "harness/tools", it), copy) }
      sandbox.folder("copy/harness/tools/agent-files/render/node_modules/markdown-exit")
      result = sandbox.run([File.join(copy, "talk/talk")], env: { "TALK_ROOT" => root, "HC_TERMINAL_ID" => "T-lead" }, input: "# 題\n新しい作業: 試し\n")
      expect([result.exit_code, result.stdout]).to eq [1, ""]
      expect(result.stderr).to include("shiki", "mise -C #{sandbox.path('copy')} run agent-files-render")
    end
  end

  requirement "markdown-exit が入っていない場合、talk は、入れるために打つコマンドを出し、何も書かずに失敗で終わる" do
    it "部品の無い置き場の talk を打つと、mise のコマンドを出す" do
      copy = sandbox.folder("copy/harness/tools")
      %w[talk lib].each { FileUtils.cp_r(File.join(Sandbox::DOTFILES, "harness/tools", it), copy) }
      result = sandbox.run([File.join(copy, "talk/talk")], env: { "TALK_ROOT" => root, "HC_TERMINAL_ID" => "T-lead" }, input: "# 題\n新しい作業: 試し\n")
      expect([result.exit_code, result.stdout]).to eq [1, ""]
      expect(result.stderr).to include("markdown-exit", "mise -C #{sandbox.path('copy')} run agent-files-render")
      expect(Dir.children(inbox)).to eq []
    end
  end

  def text = File.read(File.join(inbox, report_names.last.sub("json", "md")))

  def text_of_html(content)
    File.delete(*Dir.glob(File.join(inbox, "*")))
    expect(with_html(content).stderr).to eq ""
    text.delete_prefix("# 題\n作業: 試し\n\n").delete_suffix("\n\n本文の段落\n")
  end

  requirement "報告を書くと、talk は、報告の JSON と同じ名前の .md を、同じフォルダに書く" do
    it "JSON と名前をそろえ、一時ファイルを残さない" do
      written("# 題\n")
      expect(text).to eq "# 題\n作業: 試し\n"
      expect(Dir.children(inbox).grep(/\A\./)).to eq []
    end
  end

  requirement "報告の .md に、talk は、題・HTML の中身・本文・質問の順で書く" do
    it "4つを空行で区切って並べる" do
      expect(talk(asked("### 保存", "- 保存する", "- 戻す").sub("## 質問", "本文\n\n## 質問"), "--html", html("<p>中身</p>")).stderr).to eq ""
      expect(text).to eq "# 相談\n作業: 試し\n\n中身\n\n本文\n\n## 質問\n\n### 保存\n- 保存する\n- 戻す\n"
    end
  end

  requirement "質問を書く時、talk は、題・材料・答え・期限・待つ間を書く" do
    it ".md にも、この報告の質問だけを書く" do
      old_report(0, questions: [question("元の質問？", due: "今日")])
      written(asked("### 保存", "材料です。", "- 保存する", "- 戻す", "期限: 明日", "待つ間: 直します。"))
      expect(text).to eq "# 相談\n作業: 試し\n\n## 質問\n\n### 保存\n材料です。\n- 保存する\n- 戻す\n期限: 明日\n待つ間: 直します。\n"
    end
  end

  requirement "報告に質問が無い場合、talk は、.md に質問の見出しを書かない" do
    it "題と本文だけにする" do
      written("# 題\n\n本文\n")
      expect(text).to eq "# 題\n作業: 試し\n\n本文\n"
    end
  end

  requirement "HTML の見出し・段落・箇条書き・表・リンク・コードを、talk は、Markdown の同じ形で書く" do
    it "それぞれの要素を Markdown にする" do
      content = <<~HTML
        <h2>見出し</h2><p>段落 <a href="https://example.com/">先</a> <code>user_lists</code></p>
        <ul><li>一<ul><li>内</li></ul></li><li>二</li></ul><ol start="3"><li>三</li></ol>
        <table><tr><th colspan="1">両方</th><th></th></tr><tr><td></td><td>a|b</td></tr></table>
        <table><tr><td>見出し無し</td><td>b</td></tr></table>
        <pre><code class="language-ruby">def a
          "```"
        end</code></pre>
      HTML
      expect(text_of_html(content)).to eq [
        '## 見出し',
        '',
        '段落 [先](https://example.com/) `user_lists`',
        '',
        '- 一',
        '  - 内',
        '- 二',
        '',
        '3. 三',
        '',
        '| 両方 |  |',
        '| --- | --- |',
        '|  | a\\|b |',
        '',
        '| 見出し無し | b |',
        '| --- | --- |',
        '',
        '````ruby',
        'def a',
        '  "```"',
        'end',
        '````',
      ].join("\n")
    end
  end

  requirement "結合したマス（colspan か rowspan）のある表を、talk は、.md に HTML の表のまま書く" do
    it "またがる指定を残し、画像のデータは書かない" do
      data = "data:image/png;base64,UE5H"
      %w[colspan rowspan].each do |span|
        content = %(<table><tr><td #{span}="2" style="background:url(#{data})"><img src="#{data}" alt="画面"></td>) +
                  %(<td><a href="#{data}">先</a></td></tr></table>)
        written_text = text_of_html(content)
        expect(written_text).to start_with("<table>").and include(%(<td #{span}="2">画面</td>), "<a>先</a>")
        expect(written_text).not_to include("UE5H", "|")
      end
    end
  end

  requirement "表のマスの中に改行がある場合、talk は、改行を空白にして、表の行を1行に保つ" do
    it "br と段落を空白にする" do
      content = "<table><tr><th>見出し</th></tr><tr><td>一<br>二\n<p>三</p><ul><li>四</li></ul></td></tr></table>"
      expect(text_of_html(content)).to eq "| 見出し |\n| --- |\n| 一 二 三 - 四 |"
    end
  end

  requirement "HTML の script と style の中身を、talk は、.md に書かない" do
    it "本文の文字だけを書く" do
      expect(text_of_html("<style>p{color:red}</style><p>中身</p><script>alert(1)</script>")).to eq "中身"
    end
  end

  requirement "HTML の画像か図を、talk は、説明の文か「（図）」で書く" do
    it "img・svg・canvas の説明を書き、無ければ「（図）」にする" do
      content = %(<p><img src="data:image/png;base64,AA==" alt="画面"></p><p><img src="data:image/png;base64,AA=="></p>) +
                %(<div><svg aria-label="流れ"><rect/></svg></div><div><svg><title>構成</title></svg></div><div><canvas></canvas></div>)
      expect(text_of_html(content)).to eq "画面\n\n（図）\n\n流れ\n\n構成\n\n（図）"
    end
  end

  requirement "画像を中に入れた HTML でも、talk は、画像のデータを .md に書かない" do
    it "手元の画像も、data: の画像とリンクも、データを書かない" do
      sandbox.write("a.png", "PNG")
      content = %(<img src="a.png" alt="絵"><div style="background:url(a.png)">中</div><a href="data:image/png;base64,UE5H">先</a>)
      written_text = text_of_html(content)
      expect(written_text).to include("絵", "中", "先")
      expect(written_text).not_to include("data:", "UE5H")
    end
  end

  requirement "リンク先の途中に data: の字がある場合、talk は、リンク先を .md に残す" do
    it "データでないリンクはそのまま書く" do
      expect(text_of_html(%(<a href="https://example.com/?q=data:json,csv">先</a>))).to eq "[先](https://example.com/?q=data:json,csv)"
    end
  end

  requirement "talk print を打つと、talk は、一番新しい報告の .md の中身を出す" do
    it "新しい方の .md をそのまま出す" do
      written("# 前\n")
      sleep 1
      written("# 後\n\n本文\n")
      result = talk("", "print")
      expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "# 後\n作業: 試し\n\n本文\n", ""]
    end
  end

  requirement "報告が1件も無い場合、talk は、print で理由を出して失敗する" do
    it "標準出力には何も出さない" do
      result = talk("", "print")
      expect([result.exit_code, result.stdout, result.stderr]).to eq [1, "", "talk: space の置き場に報告がありません\n"]
    end
  end

  requirement "一番新しい報告に .md が無い場合、talk は、print で JSON の題と本文を出す" do
    it "前に書かれた報告を出す" do
      File.write(File.join(inbox, "20200101-000000.json"), JSON.generate("title" => "古い", "body" => "本文"))
      expect(talk("", "print").stdout).to eq "# 古い\n\n本文\n"
    end
  end

  requirement "報告の .md を書けない場合、talk は、理由を出して失敗し、書きかけを置き場に残さない" do
    it ".md を置く所で失敗すると、ページも JSON も残らない" do
      stub = sandbox.write("no_md.rb", <<~RUBY)
        File.singleton_class.prepend(Module.new do
          def link(source, target) = target.end_with?(".md") ? raise(Errno::ENOSPC) : super
        end)
      RUBY
      expect(refused("# 題\n", env: { "RUBYOPT" => "-r#{stub}" })).to start_with("talk: 報告を書けません: No space left on device")
      expect(Dir.children(inbox)).to eq []
    end
  end

  requirement "HTML のファイルが無いか空の場合、talk は、何も書かず、理由を伝えて失敗で終わる" do
    it "無い、空、空白だけのファイルを断る" do
      expect(refused("# 題\n", args: ["--html", sandbox.path("none.html")])).to include("ありません")
      ["", " \n"].each do |content|
        expect(refused("# 題\n", args: ["--html", html(content)])).to include("空です")
      end
      expect(refused("# 題\n", args: ["--html"])).to include("usage")
      expect(Dir.children(inbox)).to eq []
    end
  end

  def raw(*lines) = talk(markdown(*lines), fill: false)

  def written_raw(*lines)
    result = raw(*lines)
    expect([result.exit_code, result.stderr]).to eq [0, ""]
    JSON.parse(File.read(result.stdout.chomp))
  end

  def refused_work(*lines)
    before = Dir.children(inbox).sort
    result = raw(*lines)
    expect([result.exit_code, result.stdout]).to eq [1, ""]
    expect(Dir.children(inbox).sort).to eq before
    result.stderr
  end

  def work_report(number, work: nil, title: "古い報告")
    File.write(File.join(inbox, format("20200101-%06d.json", number)), JSON.generate({ "title" => title, "topic" => work }.compact))
  end

  requirement "題の次の行に「新しい作業: 名前」がある場合、talk は、名前を報告の JSON の topic に書く" do
    it "topic だけを足し、全角のコロンも読み、バッククォートは外す" do
      report = written_raw("# 題", "新しい作業: 色付け", "本文")
      expect(report.keys).to eq %w[title topic at body questions page]
      expect(report.values_at("topic", "body")).to eq ["色付け", "本文"]
      expect(written_raw("# 題", "新しい作業：`wt` の直し")["topic"]).to eq "wt の直し"
    end
  end

  requirement "題の次の行に「作業: 名前」がある場合、talk は、同じ space の報告に同じ名前がある時だけ、名前を JSON の topic に書く" do
    it "この space にある名前だけを書き、ほかの space の名前は断る" do
      work_report(0, work: "色付け")
      FileUtils.mkdir_p(File.join(root, "other"))
      File.write(File.join(root, "other/20200101-000000.json"), JSON.generate("title" => "よその作業"))
      expect(written_raw("# 題", "作業: 色付け")["topic"]).to eq "色付け"
      expect(refused_work("# 題", "作業: よその作業")).to include("ありません")
    end
  end

  requirement "題の次の行に「作業: 名前、終了」がある場合、talk は、名前を JSON の topic に、true を JSON の done に書く" do
    it "終了の報告にだけ done を書く" do
      work_report(0, work: "色付け")
      expect(written_raw("# 題", "作業: 色付け、終了").values_at("topic", "done")).to eq ["色付け", true]
    end
  end

  requirement "題と作業の行の間に空行があっても、talk は、作業の行を読む" do
    it "空行を飛ばして読み、本文の行の番号はずらさない" do
      expect(written_raw("# 題", "", " ", "新しい作業: 色付け", "", "本文").values_at("topic", "body")).to eq ["色付け", "本文"]
      expect(refused_work("# 題", "", "新しい作業: 直し", "## 質問", "残しますか？", "期限:")).to include("6行目")
    end
  end

  requirement "作業の行が無い場合、talk は、何も書かず、2つの書き方と今ある作業の名前を出して断る" do
    it "置き場が空の時と、名前がある時" do
      head = "talk: 題の次の行に、作業の名前がありません。「新しい作業: 名前」か「作業: 名前」を書いてください\n"
      expect(refused_work("# 題")).to eq "#{head}今ある作業はありません\n"
      work_report(0, work: "色付け")
      expect(refused_work("# 題", "本文", "作業: 色付け")).to eq "#{head}今ある作業（新しい順）:\n- 色付け\n"
    end
  end

  requirement "「作業:」の名前が今ある報告に無い場合、talk は、何も書かず、今ある作業の名前を新しい順に並べて断る" do
    it "同じ名前は1度だけ、新しい報告の順に並べる" do
      %w[色付け 一覧 色付け 窓].each_with_index { work_report(_2, work: _1) }
      expect(refused_work("# 題", "作業: 色ずけ"))
        .to eq "talk: 作業「色ずけ」はありません。今ある名前で書くか、「新しい作業: 名前」にしてください\n今ある作業（新しい順）:\n- 窓\n- 色付け\n- 一覧\n"
    end

    it "名前を集める間に消えた古い報告は飛ばす" do
      work_report(1, work: "色付け")
      File.symlink(File.join(inbox, "removed"), File.join(inbox, "20200101-000000.json"))
      expect(refused_work("# 題", "作業: 窓")).to end_with("今ある作業（新しい順）:\n- 色付け\n")
    end
  end

  requirement "「新しい作業:」の名前が今ある報告にある場合、talk は、何も書かず、「作業:」で書くよう伝えて断る" do
    it "バッククォートの有る無しが違っても、同じ名前と見る" do
      work_report(0, work: "色付け")
      expect(refused_work("# 題", "新しい作業: `色付け`")).to eq "talk: 作業「色付け」はもうあります。「作業: 色付け」で書いてください\n"
    end
  end

  requirement "「新しい作業:」の名前が空か12字を超える場合、talk は、何も書かず、直し方を伝えて断る" do
    it "空と12字超えを断る" do
      expect(refused_work("# 題", "新しい作業:")).to eq "talk: 作業の名前がありません。「新しい作業: 名前」の形で書いてください\n"
      expect(refused_work("# 題", "新しい作業: #{'あ' * 13}")).to eq "talk: 作業の名前は12字までにしてください（今13字: #{'あ' * 13}）\n"
    end
  end

  requirement "名前の字の数を、talk は、質問の題と同じ数え方で数える" do
    it "半角を0.5字と数え、バッククォートは数えない" do
      expect(written_raw("# 題", "新しい作業: `#{'a' * 24}`")["topic"]).to eq "a" * 24
      expect(refused_work("# 題", "新しい作業: #{'b' * 25}")).to include("今12.5字")
    end
  end

  requirement "topic の無い報告を、talk は、題を作業の名前として扱う" do
    it "題で「作業:」を書け、12字を超える題もそのまま通し、置き場の字のまま書く" do
      title = "`talk` の窓の一覧を作業ごとにまとめる"
      work_report(0, title:)
      expect(written_raw("# 次", "作業: talk の窓の一覧を作業ごとにまとめる")["topic"]).to eq title
      expect(refused_work("# 次", "新しい作業: talk の窓の一覧を作業ごとにまとめる")).to include("12字まで")
    end
  end

  requirement "終わった作業の名前で「作業:」を書くと、talk は、終わった作業を開き直した報告として書く" do
    it "done の無い報告を書く" do
      written_raw("# 題", "新しい作業: 色付け")
      written_raw("# 題", "作業: 色付け、終了")
      report = written_raw("# 題", "作業: 色付け")
      expect([report["topic"], report.key?("done")]).to eq ["色付け", false]
    end
  end

  requirement "作業の行を、talk は、ページと Markdown の本文に出さない" do
    it "ページと JSON の body に行が無い" do
      report = written_raw("# 題", "新しい作業: 色付け", "本文")
      expect(File.read(File.join(inbox, report["page"]))).not_to include("新しい作業", "色付け")
      expect(report["body"]).to eq "本文"
    end
  end

  requirement "報告の .md に、talk は、題のすぐ下に作業の名前を1行で書く" do
    it "作業の行を書き、終了の報告には終了も書く" do
      written_raw("# 題", "", "新しい作業: 色付け", "本文")
      expect(talk("", "print").stdout).to eq "# 題\n作業: 色付け\n\n本文\n"
      sleep 1
      written_raw("# 締め", "作業: 色付け、終了")
      expect(talk("", "print").stdout).to eq "# 締め\n作業: 色付け、終了\n"
    end
  end

  requirement "--help を渡すと、talk は、作業の行の3つの書き方と、見本を出す" do
    it "3つの書き方を出し、出した見本はそのまま書ける" do
      help = talk("", "--help").stdout
      expect(help).to include("新しい作業: name", "作業: name ", "作業: name、終了")
      sample = File.read(File.join(Sandbox::DOTFILES, "harness/tools/talk/sample.md"))
      expect(help).to include(sample)
      expect(written_raw(*sample.lines(chomp: true))["topic"]).to eq "権限の直し"
    end
  end
end
