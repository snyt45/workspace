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

  def talk(markdown, *args, terminal: "T-lead")
    sandbox.run([talk_bin, *args], env: { "TALK_ROOT" => root, "HC_TERMINAL_ID" => terminal }, input: markdown)
  end

  def markdown(*lines) = lines.map { "#{it}\n" }.join

  def report_names = Dir.children(inbox).grep(/\A\d{8}-\d{6}\.json\z/).sort
  def reports = report_names.map { JSON.parse(File.read(File.join(inbox, it))) }

  def written(markdown)
    result = talk(markdown)
    expect(result.stderr).to eq ""
    JSON.parse(File.read(result.stdout.chomp))
  end

  def refused(markdown, **options)
    result = talk(markdown, **options)
    expect(result.exit_code).to eq 1
    expect(result.stdout).to eq ""
    expect(Dir.glob("**/*.json", base: root)).to eq []
    result.stderr
  end

  def question(text, due: nil, meanwhile: nil, from: nil) = { "text" => text, "due" => due, "meanwhile" => meanwhile, "from" => from }

  def old_report(number, questions: [], replies: nil)
    name = format("20200101-%06d", number)
    File.write(File.join(inbox, "#{name}.json"), JSON.generate("title" => "古い#{number}", "questions" => questions))
    File.write(File.join(inbox, "#{name}.replies.json"), JSON.generate(replies)) if replies
    name
  end

  requirement "標準入力で Markdown を渡すと、talk は、打った端末の space の置き場に報告を1件書き、パスを出す" do
    it "space の名前のフォルダに、日時の名前のファイルを1つ書き、題と時刻を入れる" do
      result = talk("# 直しの報告\n")
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      expect(result.stdout).to eq "#{inbox}/#{report_names.first}\n"
      expect(Dir.children(inbox)).to eq report_names
      report = reports.first
      expect(report).to include("title" => "直しの報告", "steps" => [], "body" => "", "questions" => [])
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

  requirement "進み具合のチェックの行を、talk は、済み・今・まだの3つの状態の箱に分けて書く" do
    it "印を状態に、最初のコロンの前を見出しに、後を中身にする" do
      report = written(markdown(
        "# 題",
        "## どこまで進んだか",
        "- [x] コミット済み: spec を整理: 済み",
        "- [~] 直し中：unscope を止めるルール",
        "- [ ] まだ",
      ))
      expect(report["steps"]).to eq [
        { "state" => "done", "head" => "コミット済み", "body" => "spec を整理: 済み" },
        { "state" => "now", "head" => "直し中", "body" => "unscope を止めるルール" },
        { "state" => "next", "head" => "まだ", "body" => "" },
      ]
      expect(report["body"]).to eq ""
    end
  end

  requirement "チェックの行の後の文とほかの見出しを、talk は、Markdown のまま順番どおり本文に書く" do
    it "箱にした行と進み具合の見出しだけを除き、コードの中の見出しと印はそのまま残す" do
      report = written(markdown(
        "# 題",
        "",
        "## どこまで進んだか",
        "- [x] 済み: a",
        "",
        "3件とも済んだら、実物を見せます。",
        "",
        "## うまくいかなかったこと",
        "",
        "| 指摘 | 直し方 |",
        "|---|---|",
        "",
        "```md",
        "## 質問",
        "- [x] 例",
        "```",
        "",
        "## 次",
        "    字下げ",
      ))
      expect(report["body"]).to eq markdown(
        "3件とも済んだら、実物を見せます。",
        "",
        "## うまくいかなかったこと",
        "",
        "| 指摘 | 直し方 |",
        "|---|---|",
        "",
        "```md",
        "## 質問",
        "- [x] 例",
        "```",
        "",
        "## 次",
        "    字下げ",
      ).chomp
      expect(report["steps"].size).to eq 1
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
        expect(refused("# 題\n## 質問\n1. 残しますか？\n#{line}\n")).to include("4行目", line)
      end
      expect(refused("# 題\n## 質問\n残しますか？\n1. 見ますか？\n")).to include("3行目", "残しますか？")
    end
  end

  requirement "質問が最後の見出しでない場合、talk は、何も書かず、最後に置くよう伝えて失敗する" do
    it "質問の後に見出しがあれば断る" do
      expect(refused("#{asking}\n## 次\n続き\n")).to include("最後")
    end
  end

  requirement "返事の無い質問がある間に次を書くと、talk は、全部を最初の報告の名前付きで後ろに順に残す" do
    it "返事のファイルが無いか空なら、新しい質問の後ろに残し、何も警告しない" do
      [nil, []].each_with_index do |replies, index|
        name = old_report(index, questions: [question("元の質問？", due: "今日"), question("もっと前の質問？", from: "20190101-000000")], replies:)
        expect(written(asking)["questions"]).to eq [
          question("全部残しますか？"),
          question("元の質問？", due: "今日", from: name),
          question("もっと前の質問？", from: "20190101-000000"),
        ]
        File.delete(*Dir.glob(File.join(inbox, "*.json")))
      end
    end

    it "続けて書いても、最初の報告の名前のまま残る" do
      first = File.basename(talk(asking).stdout.chomp, ".json")
      written("# 次\n")
      expect(written("# その次\n")["questions"]).to eq [question("全部残しますか？", from: first)]
    end

    it "1つ前の報告に questions が無ければ、質問が無い物として読む" do
      File.write(File.join(inbox, "20200101-000000.json"), JSON.generate("title" => "古い", "question" => { "text" => "古い形" }))
      expect(written("# 次\n")["questions"]).to eq []
    end
  end

  requirement "1つ前の報告に返事がある場合、talk は、1つ前の報告の質問を次の報告に残さない" do
    it "返事があれば残さない" do
      old_report(0, questions: [question("答えた質問？")], replies: [{ "text" => "はい" }])
      expect(written("# 次\n")["questions"]).to eq []
    end
  end

  requirement "talk answered に答えの文を渡すと、talk は、一番新しい報告の返事として、答えの文と時刻を1件書く" do
    it "返事のファイルを書いてパスを出し、次の報告に質問を残さない" do
      old_report(0, questions: [question("前の質問？")])
      name = old_report(1, questions: [question("残しますか？")])
      result = talk("", "answered", "全部残す")
      file = File.join(inbox, "#{name}.replies.json")
      expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "#{file}\n", ""]
      replies = JSON.parse(File.read(file))
      expect(replies.map { it["text"] }).to eq ["全部残す"]
      expect(Time.iso8601(replies.first["at"]).utc_offset).to eq 9 * 3600
      expect(Dir.children(inbox).grep(/tmp/)).to eq []
      expect(written("# 次\n")["questions"]).to eq []
    end
  end

  def refused_answer(*args)
    before = Dir.children(inbox).sort.to_h { [it, File.read(File.join(inbox, it))] }
    result = talk("", "answered", *args)
    expect([result.exit_code, result.stdout]).to eq [1, ""]
    expect(Dir.children(inbox).sort.to_h { [it, File.read(File.join(inbox, it))] }).to eq before
    result.stderr
  end

  requirement "返事がもうある場合の answered を、talk は、何も書かず、ある返事の文を伝えて断る" do
    it "窓からの返事を残したまま断る" do
      old_report(0, questions: [question("残しますか？")], replies: [{ "text" => "窓から残す" }])
      expect(refused_answer("消す")).to include("もう返事", "窓から残す")
    end
  end

  requirement "一番新しい報告に質問が無い場合の answered を、talk は、何も書かず、理由を伝えて断る" do
    it "報告が無い時と、質問が無い時を断る" do
      expect(refused_answer("はい")).to include("報告がありません")
      old_report(0, questions: [question("前の質問？")])
      old_report(1)
      expect(refused_answer("はい")).to include("質問がありません")
    end
  end

  requirement "答えの文が空の場合の answered を、talk は、何も書かず、使い方を伝えて断る" do
    it "文が無いか、空白だけか、2つ以上なら断る" do
      old_report(0, questions: [question("残しますか？")])
      [[], [""], [" "], ["はい", "いいえ"]].each do |args|
        expect(refused_answer(*args)).to include("usage: talk answered")
      end
    end
  end

  requirement "報告が30件を超える場合、talk は、古い報告を返事ごと消して30件にする" do
    it "新しい30件と、残す報告の返事だけを残す" do
      names = (0...31).map { old_report(it, replies: []) }
      talk("# 次\n")
      expect(report_names.size).to eq 30
      expect(report_names.first).to eq "#{names[2]}.json"
      expect(Dir.children(inbox).grep(/replies/).sort).to eq names.drop(2).map { "#{it}.replies.json" }
    end
  end

  requirement "同じ秒に2件書かれた場合、talk は、前の報告を上書きしない" do
    it "続けて書いた3件が、別々のファイルに残る" do
      %w[一 二 三].map { |title| Thread.new { talk("# #{title}\n") } }.each(&:join)
      expect(reports.map { it["title"] }).to contain_exactly("一", "二", "三")
      expect(Dir.children(inbox).size).to eq 3
    end
  end

  requirement "--help を渡すと、talk は、複数の質問の形、answered、質問が残ること、見本を出す" do
    it "見本をそのまま渡すと、箱・本文・質問のそろった報告になる" do
      help = talk("", "--help")
      expect(help.exit_code).to eq 0
      expect(help.stdout).to include('"1. " numbered lines', 'talk answered "text"', "got no reply are kept")
      old_report(0, questions: [question("残しますか？")])
      %w[-h --help].each { expect(talk("", "answered", it).stdout).to eq help.stdout }
      expect(Dir.children(inbox).grep(/replies/)).to eq []
      File.delete(*Dir.glob(File.join(inbox, "*.json")))
      report = written(help.stdout[/^# .*/m])
      expect(report["steps"].map { it["state"] }).to eq %w[done now next]
      expect(report["body"]).not_to be_empty
      expect(report["questions"].size).to eq 2
      expect(report["questions"].map { it.values_at("text", "due", "meanwhile") }.flatten).to all(be_a(String))
    end
  end
end
