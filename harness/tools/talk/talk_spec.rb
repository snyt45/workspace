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
  let(:asking) { "# 相談\n\n## 質問\n### 全部残す\n- コミットする\n- まだしない\n" }
  let(:asked_question) { topic("全部残す", answers: ["コミットする", "まだしない"]) }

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
        expect(written(asking)["questions"]).to eq [asked_question]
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

  requirement "報告を消すと、talk は、報告の返事・コメント・ページ・.md も一緒に消す" do
    it "消した報告の名前のファイルを、前の形の画像も含めて残さない" do
      names = (0...31).map { old_report(it, replies: []) }
      names.each { |name| %w[png html md comments.json].each { File.write(File.join(inbox, "#{name}.#{it}"), it) } }
      written("# 次\n")
      expect(Dir.children(inbox).grep(/\A(#{names[0]}|#{names[1]})\./)).to eq []
      expect(Dir.children(inbox).grep(/\A#{names[2]}\./).size).to eq 6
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

  def topic(text, why: nil, answers: [], due: nil, meanwhile: nil, recommended: nil, example: nil, outcomes: nil, decided: nil, evidence: nil)
    { "text" => text, "why" => why, "answers" => answers, "due" => due, "meanwhile" => meanwhile, "from" => nil,
      "recommended" => recommended, "example" => example, "outcomes" => outcomes, "decided" => decided, "evidence" => evidence }
  end

  def confirm_lines(title = "保存", *lines) = ["### #{title}", *lines, "- コミットする", "- まだしない"]

  def evidence_file = sandbox.write("docs/plan.md", "計画")

  def choice_fields
    { "例" => "例: 18人の顧客の一覧", "a" => "- 行で書く: 列は増えない", "b" => "- 列に書く：列が1つ増える",
      "推す理由" => "推す理由: 列を足さずに済む", "前の決定" => "前の決定: 12-27 に許可で持つと決めた", "根拠" => "根拠: #{evidence_file}" }
  end

  def choice_lines(changes = {}) = ["### 除く物", *choice_fields.merge(changes).values.compact]

  def asked(*lines) = markdown("# 相談", "", "## 質問", *lines)

  requirement "案を選ぶ質問に5つの欄がそろっている場合、talk は、例・結果・前の決定・根拠を質問の JSON に書く" do
    it "例と結果と前の決定と根拠を、バッククォートを残して書き、期限と待つ間も分ける" do
      lines = choice_lines("例" => "例: `staff` の一覧", "根拠" => "根拠: `#{evidence_file}:1`")
      report = written(asked(*lines, "期限: 今日まで", "待つ間: 直します。"))
      expect(report["questions"]).to eq [topic("除く物",
        why: "推す理由: 列を足さずに済む", answers: ["行で書く", "列に書く"], due: "今日まで", meanwhile: "直します。", recommended: "行で書く",
        example: "`staff` の一覧", outcomes: ["列は増えない", "列が1つ増える"], decided: "12-27 に許可で持つと決めた", evidence: "`#{evidence_file}:1`")]
      expect(report["questions"].first.keys).to eq %w[text why answers due meanwhile from recommended example outcomes decided evidence]
    end
  end

  requirement "推す理由の行と「推し: 未確認。」の行を、talk は、欄の名前ごと JSON の why に書く" do
    it "どちらの行も、欄の名前を付けて書く" do
      expect(written(asked(*choice_lines))["questions"].first["why"]).to eq "推す理由: 列を足さずに済む"
      File.delete(*Dir.glob(File.join(inbox, "*.json")))
      lines = choice_lines("推す理由" => "推し：未確認。`本番`の数が分かれば決まる")
      expect(written(asked(*lines))["questions"].first["why"]).to eq "推し: 未確認。本番の数が分かれば決まる"
    end
  end

  requirement "案を選ぶ質問に5つの欄のどれかが無い場合、talk は、何も書かず、題と足りない物を全部伝えて断る" do
    it "欄を1つずつ抜くと、抜いた欄の名前を出す" do
      { "例" => "「例:」", "推す理由" => "「推す理由:」", "前の決定" => "「前の決定:」", "根拠" => "「根拠:」" }.each do |key, name|
        expect(refused(asked(*choice_lines(key => nil)))).to include("除く物", name), key
      end
      expect(refused(asked(*choice_lines("b" => "- 列に書く")))).to include("除く物", "答えごとの結果")
      expect(refused(asked("### 保存", "- 保存する", "- 戻す"))).to include("「例:」", "答えごとの結果", "「推す理由:」", "「前の決定:」", "「根拠:」")
    end
  end

  requirement "根拠のファイルとコミットを確かめ、talk は、全部見つかれば書き、1つでも無ければ断る" do
    def repository
      folder = sandbox.git_repository("repo")
      sandbox.write("repo/app/model.rb", "a = 1\nb = 2\nc = 3\n")
      sandbox.write("repo/app/deep/x", "x = 1\n")
      sandbox.git(folder, "add", ".")
      sandbox.git(folder, "commit", "-q", "-m", "x")
      folder
    end

    def judged(evidence, chdir:)
      markdown = with_test_work_line(asked(*choice_lines("根拠" => "根拠: #{evidence}")))
      sandbox.run([talk_bin], env: { "TALK_ROOT" => root, "HC_TERMINAL_ID" => "T-lead" }, input: markdown, chdir:)
    end

    it "打ったフォルダ、リポジトリの一番上、~/、コミットのどれかで見つかり、全部あれば書く" do
      folder = repository
      head = sandbox.git(folder, "rev-parse", "--short", "HEAD")
      File.write(File.join(Dir.home, "memo"), "")
      ["x:1", "app/model.rb:1-3", "~/memo", "コミット `#{head}`", "x:1、app/model.rb:1"].each do |evidence|
        expect(judged(evidence, chdir: File.join(folder, "app/deep")).stderr).to eq(""), evidence
      end
    end

    it "1つでも無ければ、見つからない場所を全部並べて断る。ブランチの名前とフォルダは根拠にしない" do
      folder = repository
      ["none.rb:3、コミット 0123456789", "main", "app", "~nobody-here/x"].each do |evidence|
        result = judged(evidence, chdir: folder)
        expect([result.exit_code, result.stdout]).to eq([1, ""]), evidence
        expect(result.stderr).to include("見つかりません", "絶対パス")
      end
      expect(judged("none.rb:3、コミット 0123456789", chdir: folder).stderr).to include("none.rb、0123456789")
    end
  end

  requirement "前の決定が「無し」の場合、talk は、断らずに、decided を null にし、.md に行を書かない" do
    it "前の決定だけを省いて書く" do
      expect(written(asked(*choice_lines("前の決定" => "前の決定: 無し")))["questions"].first["decided"]).to be_nil
      expect(text).not_to include("前の決定")
    end
  end

  requirement "「推し: 未確認。」の後に文がある場合、talk は、推す理由と根拠が無くても書き、recommended を null にする" do
    it "答えのある質問と、答えの無い質問を書く" do
      unsure = "推し: 未確認。本番の数が分かれば決まる"
      report = written(asked(*choice_lines("推す理由" => unsure, "根拠" => nil), "### 名前", "例: 今は talk", "前の決定: 無し", unsure))
      expect(report["questions"].map { it.values_at("recommended", "evidence") }).to eq [[nil, nil], [nil, nil]]
      expect(report["questions"].last).to eq topic("名前", why: unsure, example: "今は talk")
    end
  end

  requirement "案を選ぶ質問の推しが決まりに反する場合、talk は、何も書かず、直し方を伝えて断る" do
    it "空の未確認、推す理由との重なり、答えの無い質問の未確認の抜け、60字超えを断る" do
      expect(refused(asked(*choice_lines("推す理由" => "推し: 未確認。")))).to include("何が分かれば決まるかを書いて")
      expect(refused(asked(*choice_lines, "推し: 未確認。数が分かれば"))).to include("どちらか1つ")
      expect(refused(asked("### 名前", "例: 今は talk", "前の決定: 無し"))).to include("名前", "推し: 未確認")
      expect(refused(asked("### 名前", "例: 今は talk", "前の決定: 無し", "推す理由: 短い", "根拠: #{evidence_file}"))).to include("推し: 未確認")
      expect(refused(asked(*choice_lines("推す理由" => "推す理由: #{'あ' * 61}")))).to include("推す理由は60字まで", "今61字")
      expect(refused(asked(*choice_lines("推す理由" => "推し: 未確認。#{'あ' * 61}")))).to include("60字まで", "今61字")
      expect(written(asked(*choice_lines("推す理由" => "推す理由: #{'あ' * 60}")))["questions"].size).to eq 1
    end
  end

  requirement "案を選ぶ質問に欄の名前の無い文がある場合、talk は、何も書かず、行の番号と移す先を伝えて断る" do
    it "文の行を断る" do
      expect(refused(asked(*choice_lines, "なぜ今聞くか"))).to include("11行目: なぜ今聞くか", "例:", "本文")
    end
  end

  requirement "先頭の答えが確認の言葉で終わり、足した欄が無い場合、talk は、確認の質問の形で書く" do
    it "7つの言葉のどれでも、材料と答え、期限、待つ間だけを書く" do
      ["main に入れる", "push する", "コミットする", "PR にする", "マージする", "動いた", "仕上げる"].each do |answer|
        report = written(asked("### 確認", "4件は動いています。", "", "main へ送ります。", "- #{answer}", "- まだしない", "期限: 今日"))
        expect(report["questions"]).to eq([topic("確認", why: "4件は動いています。main へ送ります。", answers: [answer, "まだしない"], due: "今日")]), answer
        File.delete(*Dir.glob(File.join(inbox, "*.json")))
      end
    end
  end

  requirement "確認の質問の形の答えでも、足した欄がある場合、talk は、案を選ぶ質問として全部の欄を見る" do
    it "欄か結果が1つでもあれば、足りない物を断る" do
      ["例: 4件", "推す理由: 動いた", "前の決定: 無し", "根拠: a", "推し: 未確認。触れば分かる"].each do |line|
        expect(refused(asked(*confirm_lines("保存", line)))).to include("足りない物"), line
      end
      expect(refused(asked("### 保存", "- コミットする: 1件になる", "- まだしない"))).to include("足りない物")
    end
  end

  requirement "1行の質問の形を渡されると、talk は、何も書かず、「### 題」の形で書くよう伝えて断る" do
    it "見出しの下が空か、「### 」で始まらないか、番号の行があれば断る" do
      [[], ["残しますか？"], ["1. 残しますか？", "### 保存"], ["期限: 今日"], [*confirm_lines, "1. 誰が見ますか？"], [*confirm_lines, "2. "]].each do |lines|
        expect(refused(asked(*lines))).to include("「### 題」の形"), lines.join(" / ")
      end
    end
  end

  requirement "題・材料・答えにバッククォートがある場合、talk は、バッククォートを外して JSON に書く" do
    it "3つの所から外して、外した後の字数で数える" do
      report = written(asked("### `abcdefgh`の`push`", "`main` へ送ります。", "- `push` する", "- まだしない"))
      expect(report["questions"]).to eq [topic("abcdefghのpush", why: "main へ送ります。", answers: ["push する", "まだしない"])]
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
        [[*confirm_lines, *confirm_lines("`保存`")], "talk: 同じ題の質問があります（7行目: 保存）\n"],
        [confirm_lines("保存", "あ" * 40, "い" * 20, "a"), why_error.("60.5")],
        [confirm_lines("保存", "あ" * 61), why_error.("61")],
        [["### 保存", "- 仕上げる"], count_error],
        [[*confirm_lines, "- 三", "- 四"], count_error],
        [["### 保存", "- #{'あ' * 13}", "- 戻す"], "talk: 答えは12字までにしてください（5行目: #{'あ' * 13}）\n"],
        *%w[ok OK はい いいえ yes Yes no NO `ok`].map do |answer|
          [["### 保存", "- 保存する", "- #{answer}"], "talk: 答えは、する事を名指しにしてください。例「push する」（6行目: #{answer.delete('`')}）\n"]
        end,
        [["### 保存", "- 戻す", "- `戻す`: 消える"], "talk: 同じ答えがあります（6行目: 戻す）\n"],
        *[["```"], ["~~~"], ["- "], ["- : 消える"], ["期限:"], ["待つ間:"], ["例:"], ["期限: 今日", "期限: 明日"], ["待つ間: a", "待つ間: b"],
          ["例: a", "例: b"], ["推し: 未確認。a", "推し: 未確認。b"]].map do |lines|
          [["### 保存", *lines], "talk: 「## 質問」の#{4 + lines.size}行目を直してください: #{lines.last}\n"]
        end,
      ]
      table.each { |lines, message| expect(refused(asked(*lines))).to eq(message), lines.join(" / ") }

      title = "#{'あ' * 15}ｱa"
      accepted = [
        [confirm_lines(title), ->(questions) { questions.first["text"] }, title],
        [confirm_lines("保存", "あ" * 59, "aa"), ->(questions) { questions.first["why"] }, "#{'あ' * 59}aa"],
        [["### 保存", "- #{'あ' * 7}push する", "- 戻す"], ->(questions) { questions.first["answers"].size }, 2],
        [[*confirm_lines("a"), *confirm_lines("b")], ->(questions) { questions.size }, 2],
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
      expect(help.stdout).to include("### ", "案を選ぶ質問:", "確認の質問", "断る条件", 'talk answered --topic name "text"', "stays in the report that asked it")
      old_report(0, questions: [question("残しますか？")])
      %w[-h --help].each { expect(talk("", "answered", it).stdout).to eq help.stdout }
      expect(Dir.children(inbox).grep(/replies/)).to eq []
      File.delete(*Dir.glob(File.join(inbox, "*.json")))
      expect(help.stdout).to include("talk --html file.html", "--fg --bg", "--acc", "<table>")
      expect(help.stdout).to include("Code is colored", "```diff", %(<pre><code class="language-ruby">def))
      expect(help.stdout).to include("at most 1200px wide", "Hiragino Sans 15px", "can be clicked and can move", "Outside files and the network do not work")
      report = written(help.stdout[/^# .*/m])
      expect(report["body"]).not_to be_empty
      expect(report["questions"].size).to eq 2
      expect(report["questions"].map { it.values_at("text", "why", "due", "meanwhile") }.flatten).to all(be_a(String))
      expect(report["questions"].map { it["answers"].size }).to all(be_between(2, 3))
      expect(report["questions"].map { it["recommended"] }).to eq ["2人に頼む", nil]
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
      expect(page).not_to include("全部残す", "コミットする")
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

  def tables_in_chrome(hash = "", clicked: nil)
    probe = <<~JS
      <script>
      addEventListener("load", () => {
        const report = () => {
          const shown = [...document.querySelectorAll(".talk-choice")].filter((it) => !it.hidden)
          document.body.dataset.shown = shown.map((it) => it.dataset.question).join(",")
          document.body.dataset.labels = shown.filter((it) => !it.querySelector(".talk-opened").hidden).length
          document.body.dataset.title = getComputedStyle(document.querySelector(".talk-title")).fontSize
        }
        #{clicked ? "addEventListener('hashchange', report); location.hash = #{clicked.to_json}" : 'report()'}
      })
      </script></body>
    JS
    file = sandbox.write("probe.html", page.sub("</body>") { probe })
    dom = sandbox.run([chrome_app, "--headless=new", "--user-data-dir=#{sandbox.folder('profile')}", "--no-first-run", "--use-mock-keychain",
                       "--virtual-time-budget=2000", "--dump-dom", "file://#{file}#{hash}"]).stdout
    body = dom[/<body[^>]*>/]
    %w[shown labels title].map { body[/data-#{it}="([^"]*)"/, 1] }
  end

  def two_choices_and_a_confirmation
    written(asked(*choice_lines, *confirm_lines, "### 名前", "例: 今は talk", "前の決定: 無し", "推し: 未確認。使えば分かる"))
  end

  def table_of(number) = page[%r{<section class="talk-choice" data-question="#{number}">.*?</section>}m]

  requirement "案を選ぶ質問のある報告を書くと、talk は、質問ごとの表を、ページの報告の題より上に書く" do
    it "題、例、答えごとの結果、推す理由、前の決定、根拠を上から順に出し、すすめる答えに札と色を付ける" do
      two_choices_and_a_confirmation
      expect(page.index('<section class="talk-choice"')).to be < page.index('<h1 class="talk-title">')
      table = table_of(1)
      order = ["<h2>除く物</h2>", "例: 18人の顧客の一覧", "行で書く", "列は増えない", "<dt>推す理由</dt><dd>列を足さずに済む</dd>",
               "<dt>前の決定</dt><dd>12-27 に許可で持つと決めた</dd>", "<dt>根拠</dt>"]
      expect(order.map { table.index(it) }).to eq order.map { table.index(it) }.sort
      expect(table).to include(%(<tr class="talk-best"><td>行で書く<br><span class="talk-tag">すすめる答え</span></td>), "<tr><td>列に書く</td><td>列が1つ増える</td></tr>")
      expect(table.scan("すすめる答え").size).to eq 1
    end
  end

  requirement "確認の質問の場合、talk は、質問の表をページに書かない" do
    it "案を選ぶ質問の表だけを書く" do
      two_choices_and_a_confirmation
      expect(page.scan(/data-question="(\d+)"/).flatten).to eq %w[1 3]
      expect(page).not_to include("コミットする")
    end
  end

  requirement "推しが未確認の場合、talk は、札を付けず、未確認と分かれば決まる事を出す" do
    it "根拠は、書いてあれば出し、無ければ出さない。答えの無い質問は、結果の表も出さない" do
      unsure = "推し: 未確認。数が分かれば決まる"
      written(asked(*choice_lines("推す理由" => unsure), "### 名前", "例: 今は talk", "前の決定: 無し", unsure))
      expect(table_of(1)).to include("<dt>推し</dt><dd>未確認。数が分かれば決まる</dd>", "<dt>根拠</dt>", "<table>")
      expect(table_of(1)).not_to include("推す理由", "すすめる答え", "talk-best")
      expect(table_of(2)).not_to include("<table>", "根拠", "前の決定")
    end
  end

  requirement "質問の欄に HTML の記号かバッククォートがある場合、talk は、文字とコードの形で出す" do
    it "例、結果、前の決定、根拠のバッククォートをコードにし、タグは作らない" do
      written(asked(*choice_lines("例" => "例: `<b>` の一覧", "a" => "- 行で書く: `x<y` になる", "前の決定" => "前の決定: `a` に決めた",
                                  "根拠" => "根拠: `#{evidence_file}`", "推す理由" => "推す理由: <i>が要らない")))
      expect(table_of(1)).to include("例: <code>&lt;b&gt;</code> の一覧", "<td><code>x&lt;y</code> になる</td>",
                                     "<dd><code>a</code> に決めた</dd>", "<dd><code>#{evidence_file}</code></dd>", "&lt;i&gt;が要らない")
      expect(table_of(1)).not_to include("<b>", "<i>")
    end
  end

  requirement "--question に番号がある場合、talk は、番号の表だけを出して、表の上に「右で開いている質問」と出す" do
    it "本物の Chrome で、番号の表だけを出し、0 と表の無い番号では1つも出さず、番号が無ければ全部出す" do
      two_choices_and_a_confirmation
      expect(tables_in_chrome).to eq ["1,3", "0", "15px"]
      expect(tables_in_chrome("#talk-question-3")).to eq ["3", "1", "15px"]
      expect(tables_in_chrome("#talk-question-0")).to eq ["", "0", "21px"]
      expect(tables_in_chrome("#talk-question-2")).to eq ["", "0", "21px"]
    end
  end

  requirement "ページの中のリンクを押しても、talk は、出している質問の表を替えない" do
    it "本物の Chrome で、番号の形でない # に替えても、同じ表のままにする" do
      two_choices_and_a_confirmation
      expect(tables_in_chrome("#talk-question-3", clicked: "#next")).to eq ["3", "1", "15px"]
      expect(tables_in_chrome("#talk-question-3", clicked: "#talk-question-1")).to eq ["1", "1", "15px"]
    end
  end

  requirement "--help を渡すと、talk は、--question の書き方と、番号の数え方を出す" do
    it "show と turn の番号の数え方と、0 の意味を出す" do
      expect(talk("", "--help").stdout).to include("--question number (show and turn)", "from 1", "0, or a question without a table")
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
      expect(talk(asked(*confirm_lines).sub("## 質問", "本文\n\n## 質問"), "--html", html("<p>中身</p>")).stderr).to eq ""
      expect(text).to eq "# 相談\n作業: 試し\n\n中身\n\n本文\n\n## 質問\n\n### 保存\n- コミットする\n- まだしない\n"
    end
  end

  requirement "報告の .md に、talk は、質問の欄・期限・待つ間を、渡された時と同じ書き方で書く" do
    it "確認の質問は、この報告の質問だけを書く" do
      old_report(0, questions: [question("元の質問？", due: "今日")])
      lines = ["### 保存", "材料です。", "- コミットする", "- 戻す", "期限: 明日", "待つ間: 直します。"]
      written(asked(*lines))
      expect(text).to eq "# 相談\n作業: 試し\n\n## 質問\n\n#{lines.join("\n")}\n"
    end

    it "案を選ぶ質問は、5つの欄を書く" do
      lines = ["### 除く物", "例: 18人の一覧", "- 行で書く: 列は増えない", "- 列に書く: 列が増える", "推す理由: 列が要らない",
               "前の決定: 許可で持つ", "根拠: #{evidence_file}", "期限: 明日"]
      written(asked(*lines))
      expect(text).to end_with "## 質問\n\n#{lines.join("\n")}\n"
    end

    it "答えの無い未確認の質問も同じに書く" do
      lines = ["### 名前", "例: 今は talk", "推し: 未確認。使えば分かる"]
      written(asked(*lines, "前の決定: 無し"))
      expect(text).to end_with "## 質問\n\n#{lines.join("\n")}\n"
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
      expect(refused_work("# 題", "", "新しい作業: 直し", "## 質問", "### 保存", "期限:")).to include("6行目")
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
      folder = File.join(Sandbox::DOTFILES, "harness/tools/talk")
      sample = File.read(File.join(folder, "sample.md")).gsub("{talk}", folder)
      expect(help).to include(sample)
      expect(written_raw(*sample.lines(chomp: true))["topic"]).to eq "権限の直し"
    end
  end

  def evidence_table(evidence)
    written(asked(*choice_lines("根拠" => "根拠: #{evidence}")))
    table_of(1)
  end

  requirement "根拠のファイルかコミットが1つでも見つからない場合、talk は、見つからない場所を全部書いて断る" do
    it "見つからない場所だけを、質問をまたいで全部挙げ、報告を書かない" do
      sandbox.write("here.rb", "a = 1\n")
      sandbox.write("a.rb", "a = 1\nb = 2\n")
      message = refused(asked(
        *choice_lines("根拠" => "根拠: missing.rb:1、here.rb:1、other.rb、コミット 0123456789"),
        "### 別の質問", "例: x", "- する: a", "- しない: b", "推す理由: y", "前の決定: 無し", "根拠: a.rb:1、:10、a.rb:1、（補足）",
      ))
      expect(message).to include("missing.rb、other.rb、0123456789、:10、（補足）")
      expect(message).not_to include("here.rb", "a.rb")
      expect(Dir.children(inbox)).to eq []
    end
  end

  requirement "根拠が「、」だけの質問がある場合、talk は、何も書かず、見つからない根拠として断る" do
    it "別の質問の根拠が正しくても、根拠の無い質問があれば断る" do
      sandbox.write("a.rb", "a = 1\n")
      message = refused(asked(
        *choice_lines("根拠" => "根拠: a.rb:1"),
        "### 空の根拠", "例: x", "- する: a", "- しない: b", "推す理由: y", "前の決定: 無し", "根拠: 、",
      ))
      expect(message).to include("見つかりません")
    end
  end

  requirement "根拠の行の番号がファイルの行の数を超えている場合、talk は、場所と行の数を出して断る" do
    it "1行の番号でも範囲でも、超えていればファイルの行の数を添えて断る" do
      sandbox.write("short.rb", "a = 1\nb = 2\n")
      ["short.rb:3", "short.rb:1-3"].each do |evidence|
        message = refused(asked(*choice_lines("根拠" => "根拠: #{evidence}")))
        expect(message).to include(evidence, "2行")
      end
    end
  end

  requirement "根拠の行の番号が0か逆順の場合、talk は、直し方を伝えて断る" do
    it "0の行と逆順の範囲を、書かれた場所とともに断る" do
      sandbox.write("lines.rb", "a = 1\nb = 2\n")
      ["lines.rb:0", "lines.rb:2-1"].each do |evidence|
        message = refused(asked(*choice_lines("根拠" => "根拠: #{evidence}")))
        expect(message).to include(evidence, "1から始めて", "小さい順")
      end
    end
  end

  requirement "根拠を「、」で区切って複数書いた場合、talk は、質問の表に1件ずつ1行で出す" do
    it "並べた根拠を、書いた順に1件ずつ分ける" do
      first = sandbox.write("first.md", "a\n")
      second = sandbox.write("second.md", "b\n")
      expect(evidence_table("`#{first}`、`#{second}`")).to include("<dt>根拠</dt><dd><code>#{first}</code><br><code>#{second}</code></dd>")
    end
  end

  requirement "行の番号のあるファイルの根拠を、talk は、件数だけの見出しの閉じた開閉1つにまとめて書く" do
    it "開いていない details の summary に件数だけを書き、中に場所とコードを出す" do
      sandbox.write("src/sample.rb", "a = 1\nb = 2\nc = 3\n")
      table = evidence_table("src/sample.rb:2")
      expect(table).to include("<details><summary>根拠 1件</summary><ul>", %(<p class="path">src/sample.rb:2</p><pre><code>))
      expect(table).not_to include("<details open")
    end

    it "名前が「コミット」で始まるファイルも、ファイルの根拠として読む" do
      sandbox.write("コミット規約.md", "a\n")
      expect(evidence_table("コミット規約.md:1")).to include("<summary>根拠 1件</summary>", %(<p class="path">コミット規約.md:1</p>))
    end

    it "複数の根拠を、1つの開閉の中に書かれた順の並びで出す" do
      sandbox.write("a.rb", "a = 1\n")
      sandbox.write("b.rb", "b = 2\n")
      table = evidence_table("a.rb:1、b.rb:1")
      expect(table.scan("<details>").size).to eq 1
      expect(table).to include("<summary>根拠 2件</summary>")
      expect(table.index(%(<p class="path">a.rb:1</p>))).to be < table.index(%(<p class="path">b.rb:1</p>))
    end
  end

  requirement "根拠の場所の後ろに（）で文がある場合、talk は、（）の文を場所より先に開閉の中に出す" do
    it "（）の文を場所の前の行に置く" do
      sandbox.write("src/sample.rb", "a = 1\n")
      table = evidence_table("src/sample.rb:1（この行が入口）")
      expect(table).to include("<li><p>この行が入口</p>", %(<p class="path">src/sample.rb:1</p><pre><code>))
    end

    it "（）の文に（）が入れ子でも、文を場所と分けて出す" do
      sandbox.write("src/sample.rb", "a = 1\n")
      table = evidence_table("src/sample.rb:1（呼び出し元（cli）の分）")
      expect(table).to include("<li><p>呼び出し元（cli）の分</p>", %(<p class="path">src/sample.rb:1</p>))
    end
  end

  requirement "（）の中に「、」がある場合も、talk は、根拠を（）の中で分けない" do
    it "文の中の「、」を区切りにせず、2件の根拠として並べる" do
      sandbox.write("a.rb", "a = 1\n")
      sandbox.write("b.rb", "b = 2\n")
      evidence = "a.rb:1（一つ目、の文）、b.rb:1（二つ目）"
      table = evidence_table(evidence)
      expect(table.scan("<li>").size).to eq 2
      expect(table).to include("<li><p>一つ目、の文</p>", "<li><p>二つ目</p>")
      expect(table.index("一つ目、の文")).to be < table.index("二つ目")
      expect(reports.last["questions"].first["evidence"]).to eq evidence
    end
  end

  requirement "行の番号のある根拠を開くと、talk は、書かれた行と前後3行のコードを番号付きで出す" do
    it "前後3行までを番号付きの行にし、言語の色を付ける" do
      lines = (1..10).map { |number| number == 6 ? "def total = 1" : "value_#{number} = #{number}" }
      sandbox.write("src/sample.rb", "#{lines.join("\n")}\n")
      table = evidence_table("src/sample.rb:6")
      expect(table.scan(%r{<span class="ln">(\d+)</span>}).flatten).to eq %w[3 4 5 6 7 8 9]
      expect(table).to include(%(<span class="l hit"><span class="ln">6</span>), "--code-token-keyword", "--code-token-constant")
    end
  end

  requirement "開いたコードの中で、talk は、根拠に書かれた行だけ背景の色を変える" do
    it "書かれた行の範囲だけに hit を付け、前後の行には付けない" do
      sandbox.write("src/sample.rb", "#{(1..10).map { |number| "value_#{number} = #{number}" }.join("\n")}\n")
      table = evidence_table("src/sample.rb:5-6")
      expect(table.scan(%r{<span class="l hit"><span class="ln">(\d+)</span>}).flatten).to eq %w[5 6]
      expect(table).to include(%(<span class="l"><span class="ln">4</span>), %(<span class="l"><span class="ln">7</span>))
    end
  end

  requirement "色を付ける言語に当たらないファイルの場合、talk は、根拠のコードを色を付けずに出す" do
    it "行の番号は付け、色の span は付けず、記号を文字のまま出す" do
      sandbox.write("notes.txt", "a < b\nc = 1\n")
      table = evidence_table("notes.txt:1")
      details = table[%r{<details>.*?</details>}m]
      expect(details).to include(%(<span class="l hit"><span class="ln">1</span>a &lt; b</span>))
      expect(details).not_to include(%(style="color:))
    end
  end

  requirement "UTF-8でないファイルの根拠も、talk は、断らずにコードを出す" do
    it "Shift_JIS のファイルを文字化けの置き換えで読み、行の番号を付ける" do
      File.binwrite(sandbox.path("sjis.txt"), "あ = 1\n".encode("Shift_JIS"))
      table = evidence_table("sjis.txt:1")
      expect(table).to include("<details>", %(<span class="l hit"><span class="ln">1</span>))
    end
  end

  requirement "行の番号の無いファイルとコミットの根拠を、talk は、開閉にせず書かれた文字のまま出す" do
    it "ファイル名とコミットを、details にせずコードの形で並べる" do
      folder = sandbox.git_repository("repo")
      sandbox.write("repo/plain", "x = 1\n")
      sandbox.git(folder, "add", ".")
      sandbox.git(folder, "commit", "-q", "-m", "x")
      head = sandbox.git(folder, "rev-parse", "--short", "HEAD")
      markdown = with_test_work_line(asked(*choice_lines("根拠" => "根拠: plain、コミット `#{head}`")))
      result = sandbox.run([talk_bin], env: { "TALK_ROOT" => root, "HC_TERMINAL_ID" => "T-lead" }, input: markdown, chdir: folder)
      expect(result.stderr).to eq ""
      html = File.read(File.join(inbox, JSON.parse(File.read(result.stdout.chomp))["page"]))
      table = html[%r{<section class="talk-choice" data-question="1">.*?</section>}m]
      expect(table).not_to include("<details")
      expect(table).to include("<dd>plain<br>コミット <code>#{head}</code></dd>")
    end
  end

  requirement "報告を書く時、talk は、根拠のコードをページの中に書く" do
    it "ファイルの書かれた行を、ページの開閉の中に入れる" do
      sandbox.write("src/sample.rb", "def total = 1\n")
      table = evidence_table("src/sample.rb:1")
      expect(table).to include(%(<span class="l hit"><span class="ln">1</span>), "total")
    end
  end

  requirement "報告を書いた後に根拠のファイルが変わっても、talk は、ページに書いた時のコードを出す" do
    it "報告の後にファイルを書き換えても、ページは書いた時の文字のまま" do
      path = sandbox.write("src/sample.rb", "old_value = 1\n")
      evidence_table("src/sample.rb:1")
      File.write(path, "new_value = 2\n")
      expect(page).to include("old_value", "1")
      expect(page).not_to include("new_value")
    end
  end

  requirement "talk print を打つと、talk は、根拠を今と同じ1行の文字のまま出す" do
    it "行の番号と（）の文を、書いた1行のまま .md と JSON に残す" do
      sandbox.write("src/sample.rb", "a = 1\n")
      line = "根拠: src/sample.rb:1（入口）"
      written(asked(*choice_lines("根拠" => line)))
      expect(text).to include("#{line}\n")
      expect(talk("", "print").stdout).to include("#{line}\n")
      expect(reports.last["questions"].first["evidence"]).to eq "src/sample.rb:1（入口）"
    end
  end

  requirement "talk は、--help で、根拠に付けられる（）の文と、根拠で断る条件を書く" do
    it "（）の文の付け方と、見つからない時と行が超えた時に断ることを出す" do
      help = talk("", "--help").stdout
      expect(help).to include("「（文）」", "文の中の「、」では区切らない", "見つからないファイルかコミット", "ファイルの行の数を超えている")
    end
  end

  def body_section(*lines)
    written(markdown("# 題", "", *lines))
    page[%r{<div class="talk-body">.*}m]
  end

  requirement "本文に先頭の列の見出しが「場所」の表がある場合、talk は、表の代わりに件数だけの見出しの閉じた開閉1つを出す" do
    it "閉じた details の中に、文・場所・前後3行のコードを枠線なしの並びで出す" do
      lines = (1..10).map { |number| number == 6 ? "def total = 1" : "value_#{number} = #{number}" }
      sandbox.write("src/order.rb", "#{lines.join("\n")}\n")
      body = body_section("| 場所 | 何を |", "|---|---|", "| `src/order.rb:6` | 入口の判定 |")
      expect(body).to include("<details><summary>読む順 1件</summary><ul><li>")
      expect(body).not_to include("<table", "<thead>", "<th>", "<details open")
      expect(body).to include(%(<p>入口の判定</p><p class="path">src/order.rb:6</p><pre><code>))
      expect(body.scan(%r{<span class="ln">(\d+)</span>}).flatten).to eq %w[3 4 5 6 7 8 9]
      expect(body).to include(%(<span class="l hit"><span class="ln">6</span>), "--code-token-keyword", "--code-token-constant")
    end

    it "見出しにファイルの名前と説明を書かず、表の行の数だけを書く" do
      sandbox.write("src/order.rb", (1..10).map { "value_#{_1} = #{_1}" }.join("\n") + "\n")
      body = body_section("| 場所 | 何を |", "|---|---|", "| src/order.rb:2 | 一 |", "| src/order.rb:8 | 二 |")
      summary = body[%r{<summary>(.*?)</summary>}, 1]
      expect(summary).to eq "読む順 2件"
    end
  end

  requirement "閉じた行に、talk は、2列目より後ろの欄の文を先に、場所を後に出す" do
    it "複数の欄の文を並べた後に、場所の行を置く" do
      sandbox.write("src/order.rb", "a = 1\nb = 2\nc = 3\n")
      body = body_section("| 場所 | 何を | メモ |", "|---|---|---|", "| src/order.rb:2 | 二番目 | メモ二 |")
      expect(body).to include(%(<p>二番目 メモ二</p><p class="path">src/order.rb:2</p>))
    end
  end

  requirement "talk は、表の行を、書いた順に並べる" do
    it "表に書いた行の順のまま details の並びにする" do
      sandbox.write("src/order.rb", (1..10).map { "value_#{_1} = #{_1}" }.join("\n") + "\n")
      body = body_section("| 場所 | 何を |", "|---|---|", "| src/order.rb:2 | 一 |", "| src/order.rb:8 | 二 |")
      expect(body.index(%(<p>一</p><p class="path">src/order.rb:2</p>))).to be < body.index(%(<p>二</p><p class="path">src/order.rb:8</p>))
    end
  end

  requirement "先頭の列の見出しが「場所」でない表を、talk は、今と同じ表のまま出す" do
    it "details にせず、表のセルのまま出す" do
      sandbox.write("src/order.rb", "a = 1\n")
      body = body_section("| ファイル | 何を |", "|---|---|", "| src/order.rb:1 | 入口 |")
      expect(body).to include("<table>", "<th>ファイル</th>", "<td>src/order.rb:1</td>", "<td>入口</td>")
      expect(body).not_to include("<details")
    end
  end

  requirement "見出しが「場所」の表に行の番号のあるファイルが無い場合、talk は、今と同じ表のまま出す" do
    it "行の番号の無い場所の行を、details にせず表のセルのまま出す" do
      sandbox.write("docs/note.md", "x\n")
      body = body_section("| 場所 | 何を |", "|---|---|", "| docs/note.md | 入口 |")
      expect(body).to include("<table>", "<th>場所</th>", "<td>docs/note.md</td>", "<td>入口</td>")
      expect(body).not_to include("<details")
    end
  end

  requirement "開閉にする行と行の番号の無い行が同じ表にある場合、talk は、無い行を文と場所だけで出す" do
    it "行の番号の無い行を、同じ開閉の中で文と場所の行にする" do
      sandbox.write("src/order.rb", "a = 1\n")
      body = body_section("| 場所 | 何を |", "|---|---|", "| src/order.rb:1 | 入口 |", "| `docs/note.md` | 説明 |")
      expect(body.scan("<details").size).to eq 1
      expect(body).to include("<summary>読む順 2件</summary>", %(<p>入口</p><p class="path">src/order.rb:1</p><pre><code>))
      expect(body).to include(%(<li><p>説明</p><p class="path"><code>docs/note.md</code></p></li>))
    end
  end

  requirement "場所の欄に行の番号のある場所と無い場所が混ざる場合、talk は、文を1回だけ出して場所とコードを書いた順に並べる" do
    it "行の文を1回にし、行の番号の無い場所はコードを付けずに順に並べる" do
      sandbox.write("src/order.rb", "a = 1\n")
      body = body_section("| 場所 | 何を |", "|---|---|", "| `src/order.rb:1`、`docs/note.md`、`other.md` | 説明 |")
      expect(body.scan("<details").size).to eq 1
      expect(body.scan("<li>").size).to eq 1
      expect(body.scan("<p>説明</p>").size).to eq 1
      expect(body.scan("<pre>").size).to eq 1
      text = body[%r{<li>.*</li>}m]
      expect(text).to include(%(<p>説明</p><p class="path">src/order.rb:1</p>))
      expect(text).to include(%(</pre><p class="path">docs/note.md</p><p class="path">other.md</p></li>))
    end
  end

  requirement "行の番号の無い行に書いた Markdown のリンクを、talk は、押せる形のまま開閉の中に出す" do
    it "場所の欄のリンクを、エスケープせずにリンクのまま出す" do
      sandbox.write("src/order.rb", "a = 1\n")
      body = body_section("| 場所 | 何を |", "|---|---|", "| src/order.rb:1 | 入口 |", "| [PR #12](https://example.com/pull/12) | 変更の説明 |")
      expect(body).to include(%(<li><p>変更の説明</p><p class="path"><a href="https://example.com/pull/12">PR #12</a></p></li>))
    end
  end

  requirement "場所の欄が（）だけの行を、talk は、文に分けずに場所として1回だけ出す" do
    it "（）の中の文を、文と場所に分けずに1行で出す" do
      sandbox.write("src/order.rb", "a = 1\n")
      body = body_section("| 場所 | 何を |", "|---|---|", "| src/order.rb:1 | 入口 |", "| （全体） | 説明 |")
      expect(body).to include(%(<li><p>説明</p><p class="path">（全体）</p></li>))
      expect(body).not_to include("全体</p><p")
    end
  end

  requirement "コードの囲みの中に書かれた表を、talk は、書かれた文字のまま出す" do
    it "囲みの中の「場所」の表を開閉にせず、見つからないファイルでも断らない" do
      body = body_section("前の段落", "", "```md", "| 場所 | 何を |", "|---|---|", "| missing.rb:1 | x |", "```")
      expect(body).to include("<pre><code", "| 場所 | 何を |", "| missing.rb:1 | x |")
      expect(body).not_to include("<details")
    end
  end

  requirement "報告を書いた後にファイルが変わっても、talk は、書いた時のコードを出す" do
    it "表のコードを、書いた時の文字のまま残す" do
      path = sandbox.write("src/order.rb", "old_value = 1\n")
      body_section("| 場所 | 何を |", "|---|---|", "| src/order.rb:1 | 入口 |")
      File.write(path, "new_value = 2\n")
      expect(page).to include("old_value")
      expect(page).not_to include("new_value")
    end
  end

  requirement "表の、行の番号のあるファイルが見つからない場合、talk は、見つからない場所を全部書いて断る" do
    it "表の話と分かる文で、見つからない場所を全部挙げ、報告を書かない" do
      sandbox.write("src/order.rb", "a = 1\n")
      message = refused(markdown("# 題", "", "| 場所 | 何を |", "|---|---|", "| missing_a.rb:1 | A |", "| src/order.rb:1 | B |", "| missing_b.rb:2 | C |"))
      expect(message).to include("本文の表", "missing_a.rb", "missing_b.rb", "見つかりません")
      expect(message).not_to include("src/order.rb")
    end
  end

  requirement "表の行の番号がファイルの行の数を超えている場合、talk は、場所と行の数を書いて断る" do
    it "1行でも範囲でも、場所とファイルの行数を添えて断る" do
      sandbox.write("short.rb", "a = 1\nb = 2\n")
      ["short.rb:3", "short.rb:1-3"].each do |place|
        message = refused(markdown("# 題", "", "| 場所 | 何を |", "|---|---|", "| #{place} | A |"))
        expect(message).to include("本文の表", place, "2行")
      end
    end
  end

  requirement "talk print を打つと、talk は、表を、書かれた Markdown の表のまま出す" do
    it "本文と .md に、書いた表の行をそのまま残す" do
      sandbox.write("src/order.rb", "a = 1\n")
      table = ["| 場所 | 何を |", "|---|---|", "| src/order.rb:1 | 入口 |"]
      written(markdown("# 題", "", *table))
      expect(reports.last["body"]).to eq table.join("\n")
      expect(talk("", "print").stdout).to include(table.join("\n"))
    end
  end

  requirement "--help を渡すと、talk は、表と根拠が件数だけの開閉1つになる事と断る条件を出す" do
    it "件数の開閉、別の作業場所の書き方、表で断る条件を出す" do
      help = talk("", "--help").stdout
      expect(help).to include("見出しを「場所」にした表", "読む順 4件", "根拠 3件", "別の作業場所のファイルは、絶対パスか ~/", "見つからない場所を全部書いて断る", "ファイルの行の数を書いて断る", "0か逆順")
    end
  end

  requirement "HTML に書かれた表を、talk は、開閉にせずに今と同じ表のまま出す" do
    it "HTML の中の「場所」の表を変えずに置く" do
      sandbox.write("src/order.rb", "a = 1\n")
      content = "<table><tr><th>場所</th><th>何を</th></tr><tr><td>src/order.rb:1</td><td>入口</td></tr></table>"
      expect(with_html(content).stderr).to eq ""
      expect(page).to include(content)
      expect(page).not_to include("<details")
    end
  end

  requirement "場所の欄に2つの行の番号を書いた行を、talk は、文を1回だけ出して2つの場所とコードの組にする" do
    it "1つの details の中で、文を1回にし、場所とコードの組を書いた順に並べる" do
      sandbox.write("src/order.rb", (1..10).map { "value_#{_1} = #{_1}" }.join("\n") + "\n")
      body = body_section("| 場所 | 何を |", "|---|---|", "| src/order.rb:2、src/order.rb:8 | 入口と出口 |")
      expect(body.scan("<details").size).to eq 1
      expect(body.scan("<li>").size).to eq 1
      expect(body.scan("<p>入口と出口</p>").size).to eq 1
      expect(body.scan("<pre>").size).to eq 2
      item = body[%r{<li>.*</li>}m]
      expect(item).to include(%(<p>入口と出口</p><p class="path">src/order.rb:2</p><pre><code>))
      expect(item.index("src/order.rb:2")).to be < item.index("src/order.rb:8")
      expect(item).to include(%(</pre><p class="path">src/order.rb:8</p>))
    end
  end

  requirement "場所の欄に2つの見つからないファイルがある場合、talk は、2つとも書いて断る" do
    it "行の番号のあるファイルの場所を全部挙げ、報告を書かない" do
      message = refused(markdown("# 題", "", "| 場所 | 何を |", "|---|---|", "| missing_a.rb:1、missing_b.rb:2 | A |"))
      expect(message).to include("missing_a.rb", "missing_b.rb")
    end
  end

  requirement "表の行の番号が0か逆順の場合、talk は、直し方を伝えて断る" do
    it "0の行と逆順の範囲を、書かれた場所とともに断る" do
      sandbox.write("lines.rb", "a = 1\nb = 2\n")
      ["lines.rb:0", "lines.rb:2-1"].each do |place|
        message = refused(markdown("# 題", "", "| 場所 | 何を |", "|---|---|", "| #{place} | A |"))
        expect(message).to include("本文の表", place, "1から始めて", "小さい順")
      end
    end
  end

  requirement "本文とコードにU+2028がある場合も、talk は、表の開閉を出して報告を書く" do
    it "U+2028を含む本文とコードで、報告を断らずに書く" do
      sandbox.write("src/order.rb", "a = \"\u2028\"\n")
      body = body_section("行\u2028の続き", "", "| 場所 | 何を |", "|---|---|", "| src/order.rb:1 | 入口 |")
      expect(body).to include("<summary>読む順 1件</summary>", %(<p>入口</p><p class="path">src/order.rb:1</p>))
    end
  end

  requirement "開閉の中のコードの枠と書かれた行の背景を、talk は、手本の色で出す" do
    it "本物の Chrome で、開閉の中のコードだけ緑がかった暗い色にし、本文のコードは今の色のままにする" do
      sandbox.write("src/order.rb", "a = 1\n")
      written(markdown("# 題", "", "```ruby", "a = 1", "```", "", "| 場所 | 何を |", "|---|---|", "| src/order.rb:1 | 入口 |"))
      probe = <<~JS
        <script>
        addEventListener("load", () => {
          document.querySelector(".talk-body details").open = true
          const code = document.querySelector(".talk-body details pre")
          const hit = document.querySelector(".talk-body details .hit")
          const plain = document.querySelector(".talk-body > pre")
          document.body.dataset.code = getComputedStyle(code).backgroundColor
          document.body.dataset.hit = getComputedStyle(hit).backgroundColor
          document.body.dataset.plain = getComputedStyle(plain).backgroundColor
        })
        </script></body>
      JS
      dom = dom_of(page.sub("</body>", probe))
      expect(dom).to include('data-code="rgb(29, 35, 33)"', 'data-hit="rgb(74, 64, 20)"', 'data-plain="rgb(27, 20, 15)"')
    end
  end

  requirement "長い行のコードを開いても、talk は、コードの枠の中だけを横に動かせるようにし、ページの幅を広げない" do
    it "本物の Chrome で、長い行を開いたコードの枠が横に動き、ページの幅は画面の幅を超えない" do
      sandbox.write("src/long.rb", "value = #{'a' * 400}\n")
      written(markdown("# 題", "", "| 場所 | 何を |", "|---|---|", "| src/long.rb:1 | 長い行 |"))
      probe = <<~JS
        <script>
        addEventListener("load", () => {
          document.querySelector(".talk-body details").open = true
          const pre = document.querySelector(".talk-body details pre")
          document.body.dataset.scrolls = String(pre.scrollWidth > pre.clientWidth)
          document.body.dataset.overflow = getComputedStyle(pre).overflowX
          document.body.dataset.page = String(document.documentElement.scrollWidth <= document.documentElement.clientWidth)
        })
        </script></body>
      JS
      dom = dom_of(page.sub("</body>", probe))
      expect(dom).to include('data-scrolls="true"', 'data-overflow="auto"', 'data-page="true"')
    end
  end

  def report_files(name)
    %w[html md].each { |ext| File.write(File.join(inbox, "#{name}.#{ext}"), ext) }
  end

  def replace_markdown(title = "直した", work: "色付け")
    markdown("# #{title}", "作業: #{work}", "", "本文")
  end

  requirement "talk --replace を付けると、talk は、新しい報告を書いた後に同じ作業の前の報告を消す" do
    it "同じ作業の一番新しい1件だけを、ページと .md も含めて消し、古い報告とほかの作業を残す" do
      older = old_report(0, work: "色付け")
      previous = old_report(1, work: "色付け")
      other = old_report(2, work: "窓")
      [older, previous].each { |name| report_files(name) }
      result = talk(replace_markdown, "--replace", fill: false)
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      name = File.basename(result.stdout.chomp)
      expect(report_names).to eq ["#{older}.json", "#{other}.json", name]
      expect(report_names).not_to include("#{previous}.json")
      expect(Dir.glob(File.join(inbox, "#{previous}.*"))).to eq []
      expect(File.exist?(File.join(inbox, "#{older}.html"))).to be true
      expect(File.exist?(File.join(inbox, "#{other}.json"))).to be true
    end
  end

  requirement "前の報告を消すと、talk は、前の報告のページと .md も一緒に消す" do
    it "消した報告の名前のページと .md を残さない" do
      previous = old_report(0, work: "色付け")
      report_files(previous)
      result = talk(replace_markdown, "--replace", fill: false)
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      expect(Dir.glob(File.join(inbox, "#{previous}.*"))).to eq []
    end
  end

  requirement "新しい報告を書けない場合も、talk は、--replace で前の報告を消さずに残す" do
    it ".md を書く所で失敗しても、前の報告の JSON とページと .md を残す" do
      previous = old_report(0, work: "色付け")
      report_files(previous)
      stub = sandbox.write("no_md.rb", <<~RUBY)
        File.singleton_class.prepend(Module.new do
          def link(source, target) = target.end_with?(".md") ? raise(Errno::ENOSPC) : super
        end)
      RUBY
      result = talk(replace_markdown, "--replace", fill: false, env: { "RUBYOPT" => "-r#{stub}" })
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("報告を書けません")
      expected = %w[json html md].map { "#{previous}.#{it}" }.sort
      expect(Dir.children(inbox).sort).to eq expected
    end
  end

  requirement "前の報告に返事がある場合、talk は、--replace で何も書かず断る" do
    it "返事がある事と --replace を付けずに書く事を出し、前の報告を残す" do
      previous = old_report(0, work: "色付け", replies: [{ "text" => "済み", "at" => "2026-12-29T10:00:00+09:00" }])
      report_files(previous)
      result = talk(replace_markdown, "--replace", fill: false)
      expect([result.exit_code, result.stdout]).to eq [1, ""]
      expect(result.stderr).to include("返事があります", "--replace を付けずに書いてください", "#{previous}.json")
      expect(report_names).to eq ["#{previous}.json"]
    end
  end

  requirement "前の報告にコメントがある場合、talk は、--replace で何も書かず断る" do
    it "コメントがある事と --replace を付けずに書く事を出し、空の .comments.json では断らない" do
      previous = old_report(0, work: "色付け")
      comments = File.join(inbox, "#{previous}.comments.json")
      File.write(comments, JSON.generate([{ "id" => "k1", "quote" => "文", "start" => 0, "end" => 1, "text" => "直す" }]))
      result = talk(replace_markdown, "--replace", fill: false)
      expect([result.exit_code, result.stdout]).to eq [1, ""]
      expect(result.stderr).to include("コメントがあります", "--replace を付けずに書いてください", "#{previous}.json")
      expect(report_names).to eq ["#{previous}.json"]
      File.write(comments, "[]")
      replaced = talk(replace_markdown, "--replace", fill: false)
      expect([replaced.exit_code, replaced.stderr]).to eq [0, ""]
      expect(report_names).not_to include("#{previous}.json")
    end
  end

  def late_feedback(file, content)
    previous = old_report(0, work: "色付け")
    report_files(previous)
    target = File.join(inbox, "#{previous}.#{file}")
    stub = sandbox.write("late.rb", <<~RUBY)
      File.singleton_class.prepend(Module.new do
        def write(path, *args)
          late = #{target.inspect}
          super(late, #{content.inspect}) if path.to_s.end_with?(".tmp") && !File.exist?(late)
          super
        end
      end)
    RUBY
    result = talk(replace_markdown, "--replace", fill: false, env: { "RUBYOPT" => "-r#{stub}" })
    expect([result.exit_code, result.stdout.empty?]).to eq [0, false]
    expect(result.stderr).to include("残しました", "#{previous}.json")
    expect(report_names.size).to eq 2
    expect(report_names).to include("#{previous}.json")
    expect(File.exist?(File.join(inbox, "#{previous}.html"))).to be true
    expect(File.exist?(target)).to be true
  end

  requirement "新しい報告を書いている間に返事かコメントが届いた時、talk は、前の報告を残して標準エラーに出す" do
    it "書いている間に届いたコメントでも、前の報告を消さずに残す" do
      late_feedback("comments.json", '[{"id":"k1","text":"後から"}]')
    end

    it "書いている間に届いた返事でも、前の報告を消さずに残す" do
      late_feedback("replies.json", '[{"text":"後から","at":"2026-12-29T11:00:00+09:00"}]')
    end
  end

  requirement "同じ作業の前の報告が無い場合、talk は、--replace で今ある作業を並べて断る" do
    it "新しい作業の名前で渡すと、今ある作業を新しい順に並べて断り、何も書かない" do
      old_report(0, work: "色付け")
      old_report(1, work: "窓")
      result = talk(markdown("# 直した", "新しい作業: 一覧"), "--replace", fill: false)
      expect([result.exit_code, result.stdout]).to eq [1, ""]
      expect(result.stderr).to include("一覧", "前の報告がありません", "今ある作業（新しい順）:\n- 窓\n- 色付け")
      expect(report_names).to eq ["20200101-000000.json", "20200101-000001.json"]
    end

    it "置き場に報告が無い時は、今ある作業が無いと伝える" do
      result = talk(markdown("# 直した", "新しい作業: 一覧"), "--replace", fill: false)
      expect([result.exit_code, result.stdout]).to eq [1, ""]
      expect(result.stderr).to include("今ある作業はありません")
    end
  end

  requirement "talk は、--replace と --html をどちらの順に書いても同じ結果にする" do
    it "2つの順でも前の報告を置き換え、HTML をページの上に置く" do
      content = "<p>図の中身</p>"
      file = html(content)
      outcomes = [["--replace", "--html", file], ["--html", file, "--replace"]].map do |args|
        previous = old_report(0, work: "色付け")
        result = talk(replace_markdown, *args, fill: false)
        expect([result.exit_code, result.stderr]).to eq [0, ""]
        report = JSON.parse(File.read(result.stdout.chomp))
        rendered = File.read(File.join(inbox, report["page"]))
        old_left = report_names.include?("#{previous}.json")
        FileUtils.rm_rf(inbox)
        FileUtils.mkdir_p(inbox)
        { "old_left" => old_left, "has_html" => rendered.include?(content), "title" => report["title"], "body" => report["body"] }
      end
      expect(outcomes.uniq.size).to eq 1
      expect(outcomes.first).to eq("old_left" => false, "has_html" => true, "title" => "直した", "body" => "本文")
    end
  end

  requirement "--replace を付けずに書くと、talk は、前の報告を消さない" do
    it "同じ作業の前の報告を残し、新しい報告を増やす" do
      previous = old_report(0, work: "色付け")
      result = talk(replace_markdown, fill: false)
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      expect(report_names.size).to eq 2
      expect(report_names).to include("#{previous}.json")
    end
  end

  requirement "報告が上限の30件ある時に --replace を打つと、talk は、関係の無い報告を消さない" do
    it "前の報告だけを消し、一番古い報告を残して30件を保つ" do
      names = (0...30).map { |number| old_report(number, work: number == 29 ? "色付け" : "作業#{number}") }
      result = talk(replace_markdown, "--replace", fill: false)
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      expect(report_names.size).to eq 30
      expect(report_names).not_to include("#{names[29]}.json")
      expect(report_names).to include("#{names[0]}.json")
    end
  end

  requirement "前の報告を残した時は、talk は、置き場が上限でも前の報告を消さない" do
    it "30件で後の報告が全部答えていない質問を持つ時も、残した前の報告を残す" do
      previous = old_report(0, work: "色付け")
      report_files(previous)
      (1...30).each { |number| old_report(number, work: "作業#{number}", questions: [question("一")]) }
      target = File.join(inbox, "#{previous}.comments.json")
      stub = sandbox.write("late.rb", <<~RUBY)
        File.singleton_class.prepend(Module.new do
          def write(path, *args)
            late = #{target.inspect}
            super(late, '[{"id":"k1","text":"後から"}]') if path.to_s.end_with?(".tmp") && !File.exist?(late)
            super
          end
        end)
      RUBY
      result = talk(replace_markdown, "--replace", fill: false, env: { "RUBYOPT" => "-r#{stub}" })
      expect(result.exit_code).to eq 0
      expect(result.stderr).to include("残しました")
      expect(report_names.size).to eq 31
      expect(report_names).to include("#{previous}.json")
      expect(File.exist?(target)).to be true
    end
  end

  requirement "前の報告に答えていない質問がある場合も、talk は、--replace で前の報告と質問を消す" do
    it "返事が無ければ断らず、前の報告と一緒に質問を消す" do
      previous = old_report(0, work: "色付け", questions: [question("一")])
      result = talk(replace_markdown, "--replace", fill: false)
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      expect(report_names.size).to eq 1
      expect(report_names).not_to include("#{previous}.json")
    end
  end

  requirement "--help を渡すと、talk は、--replace の書き方と断る条件を出す" do
    it "置き換えの順、--html との順、返事とコメントと前の報告の無い時の断り方を出す" do
      help = talk("", "--help").stdout
      expect(help).to include("--replace", "同じ作業の、書く前に一番新しかった報告", "どちらの順", "--html", "返事があります", "コメントがあります",
                              "--replace を付けずに書いてください", "新しい順", "前の報告を残し", "標準エラー", "答えていない質問",
                              "except that --replace removes the newest earlier report of the work even if it has unanswered questions",
                              "write them again in the fixed report")
    end
  end
end
