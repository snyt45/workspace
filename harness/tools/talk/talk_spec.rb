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
  let(:asking) { "# 相談\n\n## 質問\n### 全部残す\n- コミットする\n- まだしない\n困っている事: 未保存\n答えると変わる事: 残る\n放っておくと: 消える\n推す理由: 通った\n" }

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
    fields = { "title" => title, "topic" => work, "questions" => questions }.compact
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

  def confirm_lines(without: nil)
    ["### 直しを送る", "- 送る", "- まだ送らない", "困っている事: ここだけにある", "答えると変わる事: 使える", "放っておくと: 失う",
     "推す理由: テストが通った"].reject { without && it.start_with?(without) }
  end

  requirement "質問に「困っている事:」の行があると、talk は、確認の質問として読み、欄の文を JSON に書く" do
    it "5つの欄と、おすすめの先頭の答えを書く" do
      report = written(asked(*confirm_lines, "気をつける事: 未確認"))
      expect(report["questions"].first.values_at("trouble", "change", "if_left", "why", "caution", "recommended"))
        .to eq ["ここだけにある", "使える", "失う", "推す理由: テストが通った", "未確認", "送る"]
    end
  end

  requirement "確認の質問に「答えると変わる事:」「放っておくと:」「推す理由:」か2〜3個の答えが足りない場合、talk は、報告を書かず、足りない物を全部並べて失敗で終わる" do
    it "足りない物を全部出して、何も書かない" do
      result = talk(asked("### 直しを送る", "困っている事: ここだけにある"))
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("答えると変わる事", "放っておくと", "推す理由", "2〜3個の答え")
      expect(report_names).to eq []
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
    it "題を入れる" do
      written(asking)
      expect(reports.first["page"]).to eq report_names.first.sub("json", "html")
      expect(page).to include("<title>相談</title>")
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

    it "前の報告の隣にコメントの記録が残っていても、同じように置き換える" do
      previous = old_report(0, work: "色付け")
      report_files(previous)
      base = previous.delete_suffix(".json")
      File.write(File.join(inbox, "#{base}.comments.json"), JSON.generate([{ "id" => "c1", "text" => "残り" }]))
      result = talk(replace_markdown, "--replace", fill: false)
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      expect(report_names).to eq [File.basename(result.stdout.chomp)]
      expect(Dir.glob(File.join(inbox, "#{base}.*"))).to eq []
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

  def bar_row(label)
    page.split('<div class="talk-bars-row">').drop(1).find { |row| row.start_with?(%(<div class="talk-bars-label">#{label}</div>)) }
  end

  def markdown_of_last_report
    File.read(File.join(inbox, reports.last["page"].sub(/\.html\z/, ".md")))
  end

  def numbered_file
    sandbox.write("app/model.rb", (1..12).map { |number| "line #{number} = #{number}\n" }.join)
  end

  requirement "class が bars の表を、talk は、最大の数との比の長さの前後の棒と書かれた数字で出す" do
    it "題と凡例と数字の文字を出し、棒の長さを表の一番大きい数との比で決める" do
      content = <<~HTML
        <table class="bars" data-good="less"><caption>検査の時間</caption>
        <tr><th></th><th>前</th><th>後</th></tr>
        <tr><td>talk</td><td>1,000件</td><td>250件</td></tr>
        <tr><td>agent</td><td>400件</td><td>500件</td></tr></table>
      HTML
      expect(with_html(content).exit_code).to eq 0
      expect(page).to include("検査の時間", ">前<", ">後<", "1,000件", "250件", "400件", "500件")
      expect(page).to include("width:72.0%", "width:18.0%", "width:28.8%", "width:36.0%")
    end

    it "1未満の数だけの表でも、一番大きい数との比で棒を出し、先頭が点の小数も読む" do
      content = %(<table class="bars" data-good="less"><tr><th></th><th>前</th><th>後</th></tr><tr><td>a</td><td>.5秒</td><td>0.25秒</td></tr></table>)
      expect(with_html(content).exit_code).to eq 0
      expect(page).to include(".5秒", "0.25秒", "width:72.0%", "width:36.0%")
    end
  end

  requirement "bars の表の後の棒と数字を、talk は、data-good が less なら増えた行、more なら減った行で赤にする" do
    it "less では増えた後だけを赤にし、more では減った後だけを赤にする" do
      less = %(<table class="bars" data-good="less"><tr><th></th><th>前</th><th>後</th></tr><tr><td>talk</td><td>10秒</td><td>5秒</td></tr><tr><td>agent</td><td>10秒</td><td>15秒</td></tr></table>)
      expect(with_html(less).exit_code).to eq 0
      expect(bar_row("talk")).not_to include("talk-bars-worse")
      expect(bar_row("agent")).to include("talk-bars-after talk-bars-worse", "talk-bars-val-worse")
      more = %(<table class="bars" data-good="more"><tr><th></th><th>前</th><th>後</th></tr><tr><td>talk</td><td>10件</td><td>5件</td></tr><tr><td>agent</td><td>10件</td><td>15件</td></tr></table>)
      expect(with_html(more).exit_code).to eq 0
      expect(bar_row("talk")).to include("talk-bars-after talk-bars-worse", "talk-bars-val-worse")
      expect(bar_row("agent")).not_to include("talk-bars-worse")
    end
  end

  requirement "talk は、bars の表の data-good や数や単位が正しくないと、報告を書かず書き方を出して失敗する" do
    it "data-good の書き方と、読めない欄の文字と、そろわない単位を出して、どれも何も書かない" do
      header = "<tr><th></th><th>前</th><th>後</th></tr>"
      cases = [
        [%(<table class="bars" data-good="same">#{header}<tr><td>a</td><td>1秒</td><td>2秒</td></tr></table>), ["data-good", "less", "more"]],
        [%(<table class="bars" data-good="less">#{header}<tr><td>a</td><td>約</td><td>2秒</td></tr></table>), ["約"]],
        [%(<table class="bars" data-good="less">#{header}<tr><td>a</td><td>1秒</td><td>2件</td></tr></table>), ["秒", "件"]],
        [%(<table class="bars" data-good="less">#{header}<tr><td>a</td><td>-5秒</td><td>2秒</td></tr></table>), ["-5秒"]],
        [%(<table class="bars" data-good="less">#{header}<tr><td>a</td><td>1分30秒</td><td>2分</td></tr></table>), ["1分30秒"]],
      ]
      cases.each do |content, words|
        result = with_html(content)
        expect([result.exit_code, result.stdout]).to eq [1, ""]
        expect(result.stderr).to include(*words)
        expect(report_names).to eq []
      end
    end
  end

  requirement "class が code の details を、talk は、閉じた開閉にし、開くと場所と前後3行の色付きのコードを出す" do
    it "前後3行を色付きで出し、先頭の style と script を残し、pre があればファイルを読まない" do
      numbered_file
      content = <<~HTML
        <style>.custom{color:red}</style>
        <script>var x = 1</script>
        <details class="code" open><summary>題を出す所</summary>app/model.rb:6-7</details>
        <details class="code"><summary>書いたコード</summary><pre><code class="language-ruby">def x = 1</code></pre></details>
      HTML
      expect(with_html(content).exit_code).to eq 0
      expect(page).to include("<style>.custom{color:red}</style>", "<script>var x = 1</script>")
      expect(page).to include(%(<details class="code"><summary>題を出す所</summary><ul><li><p class="path">app/model.rb:6-7</p>))
      expect(page).to include('<span class="ln">3</span>', '<span class="ln">10</span>')
      expect(page).not_to include('<span class="ln">2</span>', '<span class="ln">11</span>')
      expect(page.scan('class="l hit"').size).to eq 2
      expect(page[/<details class="code"><summary>題を出す所<\/summary>.*?<\/details>/m]).to include("style=\"color:")
      expect(page).to include(%(<details class="code"><summary>書いたコード</summary><pre><code class="language-ruby">))
    end
  end

  requirement "class が code の details のファイルや行が無いと、talk は、報告を書かず見つからない場所を出す" do
    it "無いファイルの場所と、行の数より後ろの場所を出して、どちらも何も書かない" do
      numbered_file
      cases = [
        [%(<details class="code"><summary>題</summary>no/such/file.rb:1-2</details>), ["no/such/file.rb:1-2"]],
        [%(<details class="code"><summary>題</summary>app/model.rb:1-13</details>), ["app/model.rb:1-13", "12行"]],
        [%(<details class="code"><summary>題</summary>app/model.rb</details>), ["app/model.rb", "行の番号"]],
      ]
      cases.each do |content, words|
        result = with_html(content)
        expect([result.exit_code, result.stdout]).to eq [1, ""]
        expect(result.stderr).to include(*words)
        expect(report_names).to eq []
      end
    end
  end

  requirement "部品を使った HTML を渡すと、talk は、.md に棒の表と箱の文と summary と場所を分けて残す" do
    it "数字の表と箱の文と、summary と場所を分けた行と、pre のコードを書く" do
      numbered_file
      content = <<~HTML
        <style>.custom{color:red}</style>
        <p class="conclusion">結論の文</p>
        <div class="warn"><b>注意</b>の文</div>
        <table class="bars" data-good="less"><caption>検査の時間</caption>
        <tr><th></th><th>前</th><th>後</th></tr><tr><td>talk</td><td>10秒</td><td>5秒</td></tr></table>
        <details class="code"><summary>題を出す所</summary>app/model.rb:6-7</details>
        <details class="code"><summary>書いたコード</summary><p>説明の文</p><pre><code class="language-ruby">def x = 1</code></pre><pre><code class="language-ruby">def y = 2</code></pre></details>
      HTML
      expect(with_html(content).exit_code).to eq 0
      md = markdown_of_last_report
      expect(md).to include("結論の文", "**注意**の文")
      expect(md).to include("|  | 前 | 後 |", "| talk | 10秒 | 5秒 |")
      expect(md).to include("題を出す所\n\napp/model.rb:6-7")
      expect(md).not_to include("題を出す所app/model.rb")
      expect(md).to include("書いたコード", "説明の文", "```ruby\ndef x = 1\n```", "def y = 2")
      expect(md).not_to include("color:red")
    end
  end

  requirement "HTML の報告に閉じた開閉があると、talk は、.md の中で、開閉の題と中身を <details> と </details> の行で囲んで書く" do
    it "class が code の開閉と class の無い開閉を、どちらも囲む" do
      content = <<~HTML
        <details class="code"><summary>書いたコード</summary><pre><code class="language-ruby">def x = 1</code></pre></details>
        <details><summary>補足の題</summary><p>補足の中身</p></details>
      HTML
      expect(with_html(content).exit_code).to eq 0
      md = markdown_of_last_report
      expect(md).to include("<details>\n\n書いたコード\n\n```ruby\ndef x = 1\n```\n\n</details>")
      expect(md).to include("<details>\n\n補足の題\n\n補足の中身\n\n</details>")
    end
  end

  requirement "部品の class の無い HTML を渡すと、talk は、書いた HTML を変えずに本文にする" do
    it "部品の無い HTML をそのままページに入れる" do
      content = %(<div class="custom" data-x='1'>  手書きのまま  </div>\n<p>文</p>)
      expect(with_html(content).exit_code).to eq 0
      expect(page).to include(content)
    end
  end

  requirement "talk は、--help で3つの部品の書き方と、部品を使った HTML の見本を出す" do
    it "部品の class と data-good の書き方と、見本の棒の表と箱と開閉を出す" do
      result = sandbox.run([talk_bin, "--help"], env: { "TALK_ROOT" => root, "HC_TERMINAL_ID" => "T-lead" })
      expect([result.exit_code, result.stderr]).to eq [0, ""]
      expect(result.stdout).to include(%(class="bars"), %(data-good="less"), %(class="conclusion"), %(class="warn"), %(class="code"))
      expect(result.stdout).to include("検査の時間", "題を出す所")
    end
  end
end
