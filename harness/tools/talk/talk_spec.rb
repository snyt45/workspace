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

  before do
    sandbox.fake_command("hc", replies: { "get T-lead" => JSON.generate("labels" => { "herdr.space" => "sp1" }) })
    sandbox.fake_command("herdr-app", replies: { "ls" => JSON.generate("spaces" => [{ "id" => "sp1", "name" => "dots" }]) })
    FileUtils.mkdir_p(inbox)
  end

  def talk(markdown, *args, fill: true)
    markdown = with_test_work_line(markdown) if fill
    sandbox.run([talk_bin, *args], env: { "TALK_ROOT" => root, "HC_TERMINAL_ID" => "T-lead" }, input: markdown)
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

  def old_report(number, work:, replies: nil, questions: nil)
    name = format("20200101-%06d", number)
    fields = { "title" => "古い#{number}", "topic" => work }
    fields["questions"] = questions if questions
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

  requirement "同じ秒に2件書かれた場合、talk は、前の報告を上書きしない" do
    it "続けて書いた3件が、別々のファイルに残る" do
      %w[一 二 三].map { |title| Thread.new { talk("# #{title}\n新しい作業: #{title}\n", fill: false) } }.each(&:join)
      expect(reports.map { it["title"] }).to contain_exactly("一", "二", "三")
      expect(Dir.children(inbox).size).to eq 9
      expect(reports.map { File.read(File.join(inbox, it["page"]))[%r{<title>(.*)</title>}, 1] }).to eq reports.map { it["title"] }
    end
  end

  def html(content)
    file = sandbox.path("report.html")
    File.write(file, content)
    file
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

  def question_markdown(*fields, body: [])
    markdown("# 頼み方", "作業: 権限", "", *body, "## 質問", "### 頼み方", *fields)
  end

  def question_fields
    ["目的: 今週中に見てもらう", "決める事: 2人に頼みますか", "おすすめ: 2本ずつに切れる",
     "", "| | 2人に頼む | 1人に頼む |", "|---|---|---|", "| 困る所 | `a\\|b` は未確認 | 遅い |", "",
     "返事が無い間: 1本目を直します", "根拠: #{talk_bin}:1"]
  end

  requirement "目的、決める事、おすすめ、返事が無い間のどれかが無い質問を受け取ると、talk は足りない項目の名前を出して断る" do
    it "無い項目を全部並べて、何も書かない" do
      result = talk(question_markdown("根拠: #{talk_bin}:1").sub("作業:", "新しい作業:"), fill: false)
      expect([result.exit_code, result.stdout]).to eq [1, ""]
      expect(result.stderr).to include("「目的:」、「決める事:」、「おすすめ:」、「返事が無い間:」")
      expect(report_names).to eq []
    end
  end

  requirement "talk print が出す Markdown を talk に渡すと、同じ質問として保存できる" do
    it "表の中の | と根拠も含めて、同じ中身になる" do
      expect(talk(question_markdown(*question_fields).sub("作業:", "新しい作業:"), fill: false).stderr).to eq ""
      result = talk(talk("", "print", fill: false).stdout, fill: false)
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      first, second = reports.map { it["questions"] }
      expect(second).to eq first
      expect(first.first).to include("recommended" => "2人に頼む", "rows" => [["困る所", "`a|b` は未確認", "遅い"]])
    end
  end

  def old_reports(count, &fields)
    (0...count).map { |number| "#{old_report(number, work: "古い", **fields.call(number))}.json" }
  end

  requirement "置き場の報告が上限の30件を超えると、talk は、答えていない質問がある一番古い報告を残す" do
    it "答えていない質問がある報告を残し、無い報告を古い順に消す" do
      names = old_reports(33) do |number|
        number == 1 ? { questions: [{ "text" => "どちらにするか" }] } : {}
      end
      result = talk("# 新しい\n")
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      written = File.basename(result.stdout.chomp)
      expect(report_names).to eq (names - names.values_at(0, 2, 3, 4)) + [written]
    end
  end
end
