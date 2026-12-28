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

  def old_report(number, question: nil, replies: nil)
    name = format("20200101-%06d", number)
    File.write(File.join(inbox, "#{name}.json"), JSON.generate("title" => "古い#{number}", "question" => question && { "text" => question }))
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
      expect(report).to include("title" => "直しの報告", "steps" => [], "body" => "", "question" => nil)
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
      expect(report["question"]).to be_nil
    end
  end

  requirement "質問の見出しの中身を、talk は、質問の文・期限・待つ間に進める事に分けて書く" do
    it "期限と待つ間があれば入れ、無ければ null にする" do
      full = written("# 題\n\n```unscope``` を止めます。\n\n## 質問\n\n誰に見てもらいますか？\n期限: 今日まで\n待つ間: ①を直します。\n")
      expect(full["question"]).to eq("text" => "誰に見てもらいますか？", "due" => "今日まで", "meanwhile" => "①を直します。")
      expect(full["body"]).to eq "```unscope``` を止めます。"
      expect(JSON.parse(File.read(talk(asking).stdout.chomp))["question"]).to eq("text" => "全部残しますか？", "due" => nil, "meanwhile" => nil)
    end
  end

  requirement "質問の文が無いか知らない形の行がある場合、talk は、何も書かず、直す行を伝えて失敗する" do
    it "質問の文が無ければ、質問の文が無いと伝える" do
      ["# 題\n## 質問\n", "# 題\n## 質問\n期限: 今日\n"].each do |markdown|
        expect(refused(markdown)).to include("質問の文")
      end
    end

    it "2行目の文、空の期限、2つ目の期限は、行の番号と中身を伝える" do
      ["もう1つの質問？", "期限:", "期限: 明日"].each do |line|
        expect(refused("# 題\n## 質問\n残しますか？\n期限: 今日\n#{line}\n")).to include("5行目", line)
      end
    end
  end

  requirement "質問が最後の見出しでない場合、talk は、何も書かず、最後に置くよう伝えて失敗する" do
    it "質問の後に見出しがあれば断る" do
      expect(refused("#{asking}\n## 次\n続き\n")).to include("最後")
    end
  end

  requirement "1つ前の質問に返事が無い場合、talk は、報告を書いた上で、消えた質問の文を伝える" do
    it "返事のファイルが無いか空なら、書いた上で伝える" do
      [nil, []].each_with_index do |replies, index|
        old_report(index, question: "前の質問#{index}？", replies:)
        result = talk("# 次\n")
        expect(result.exit_code).to eq 0
        expect(File.exist?(result.stdout.chomp)).to be true
        expect(result.stderr).to include("窓から消えました", "前の質問#{index}？")
        File.delete(result.stdout.chomp)
      end
    end

    it "返事があるか、1つ前に質問が無ければ、何も伝えない" do
      old_report(0, question: "もっと前の質問？")
      old_report(1, question: "答えた質問？", replies: [{ "text" => "はい" }])
      expect(talk("# 次\n").stderr).to eq ""
      expect(talk("# その次\n").stderr).to eq ""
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

  requirement "--help を渡すと、talk は、渡す Markdown の見本を出す" do
    it "見本をそのまま渡すと、箱・本文・質問のそろった報告になる" do
      help = talk("", "--help")
      expect(help.exit_code).to eq 0
      report = written(help.stdout[/^# .*/m])
      expect(report["steps"].map { it["state"] }).to eq %w[done now next]
      expect(report["body"]).not_to be_empty
      expect(report["question"].values).to all(be_a(String))
    end
  end
end
