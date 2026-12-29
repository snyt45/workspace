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

  requirement "同じ秒に2件書かれた場合、talk は、前の報告を上書きしない" do
    it "続けて書いた3件が、別々のファイルに残る" do
      %w[一 二 三].map { |title| Thread.new { talk("# #{title}\n新しい作業: #{title}\n", fill: false) } }.each(&:join)
      expect(reports.map { it["title"] }).to contain_exactly("一", "二", "三")
      expect(Dir.children(inbox).size).to eq 9
      expect(reports.map { File.read(File.join(inbox, it["page"]))[%r{<title>(.*)</title>}, 1] }).to eq reports.map { it["title"] }
    end
  end

  def replies_of(name)
    file = File.join(inbox, "#{name}.replies.json")
    File.exist?(file) ? JSON.parse(File.read(file)) : nil
  end

  def answered(work, answer) = talk("", "answered", "--topic", work, answer)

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
  end

  def evidence_file = sandbox.write("docs/plan.md", "計画")

  def choice_fields
    { "例" => "例: 18人の顧客の一覧", "a" => "- 行で書く: 列は増えない", "b" => "- 列に書く：列が1つ増える",
      "推す理由" => "推す理由: 列を足さずに済む", "前の決定" => "前の決定: 12-27 に許可で持つと決めた", "根拠" => "根拠: #{evidence_file}" }
  end

  def choice_lines(changes = {}) = ["### 除く物", *choice_fields.merge(changes).values.compact]

  def asked(*lines) = markdown("# 相談", "", "## 質問", *lines)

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

  requirement "報告を書くと、talk は、報告の隣に同じ名前のページを1つ残し、JSON の page にページのファイル名を書く" do
    it "題を入れ、質問は入れない" do
      written(asking)
      expect(reports.first["page"]).to eq report_names.first.sub("json", "html")
      expect(page).to include("<title>相談</title>")
      expect(page).not_to include("全部残す", "コミットする")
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

  requirement "talk print を打つと、talk は、一番新しい報告の .md の中身を出す" do
    it "新しい方の .md をそのまま出す" do
      written("# 前\n")
      sleep 1
      written("# 後\n\n本文\n")
      result = talk("", "print")
      expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "# 後\n作業: 試し\n\n本文\n", ""]
    end
  end

  def raw(*lines) = talk(markdown(*lines), fill: false)

  def written_raw(*lines)
    result = raw(*lines)
    expect([result.exit_code, result.stderr]).to eq [0, ""]
    JSON.parse(File.read(result.stdout.chomp))
  end

  requirement "題の次の行に「新しい作業: 名前」がある場合、talk は、名前を報告の JSON の topic に書く" do
    it "topic だけを足し、全角のコロンも読み、バッククォートは外す" do
      report = written_raw("# 題", "新しい作業: 色付け", "本文")
      expect(report.keys).to eq %w[title topic at body questions page]
      expect(report.values_at("topic", "body")).to eq ["色付け", "本文"]
      expect(written_raw("# 題", "新しい作業：`wt` の直し")["topic"]).to eq "wt の直し"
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
end
