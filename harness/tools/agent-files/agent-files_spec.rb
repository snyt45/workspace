require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "../lib/fake_terminal_browser"
require "open3"
require "shellwords"
require "timeout"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }
  after { Array(@tmp_dirs).each { FileUtils.rm_rf(it) } }

  let(:state) { sandbox.folder("state") }
  let(:work) { sandbox.folder("work") }
  let(:history_file) { File.join(state, "reads.tsv") }
  let(:reads) { File.join(state, "reads") }
  let(:talk_root) { sandbox.path("talk") }
  let(:agent_files_bin) { File.join(Sandbox::DOTFILES, "harness/tools/agent-files/agent-files") }
  let(:fake_network) { File.join(Sandbox::DOTFILES, "harness/tools/agent-files/fake_network.mjs") }

  before do
    sandbox.fake_command("hc", replies: { "get T-own" => JSON.generate("labels" => { "name" => "wren" }) }, then_ruby: %q{abort "hc: no such terminal" if ARGV[1] == "T-lost"})
    sandbox.fake_command("nvim")
    sandbox.fake_command("open")
    { "plan-a.txt" => "# 案A\n", "plan-b.txt" => "# 案B\n", "shot.png" => "png", "run.log" => "log\n",
      "paper.pdf" => "%PDF", "note.md" => "# 本文\n", "page.html" => "<style>p{}</style><h1>見出し</h1>\n<p>本文</p>\n" }
      .each { sandbox.write("work/#{it.first}", it.last) }
  end

  def run_agent_files(*args, env: {}, input: nil)
    full_env = { "XDG_STATE_HOME" => state, "TALK_ROOT" => talk_root, "HC_TERMINAL_ID" => nil, "COLUMNS" => "120" }.merge(env)
    sandbox.run([agent_files_bin, *args], env: full_env, chdir: work, input:)
  end

  def agent_files(*args, pick: nil, **options)
    sandbox.fake_command("fzf", reads_input: true, picks: pick)
    run_agent_files(*args, **options)
  end

  def reply(message)
    run_agent_files("from-reply", input: JSON.generate("last_assistant_message" => message))
  end

  def history
    File.exist?(history_file) ? File.readlines(history_file, chomp: true).map { it.split("\t", -1) } : []
  end

  def entry(source, title, from: "-", time: "2026-12-18 11:58", path: source)
    [time, from, title, path, source].join("\t") + "\n"
  end

  def report(name, title:, space: "dotfiles", at: "2026-12-18T11:58:00+09:00", page: "<p>ページの文字</p>", markdown: "# #{title}\n")
    base = "talk/#{space}/#{name}"
    sandbox.write("#{base}.html", page) if page
    sandbox.write("#{base}.md", markdown) if markdown
    sandbox.write("#{base}.json", JSON.generate("title" => title, "at" => at, "page" => "#{name}.html"))
  end

  let(:fake) { sandbox.folder("fake") }
  let(:run_folder) { (@tmp_dirs ||= []).push(Dir.mktmpdir("af-run-", "/tmp")).last }

  def install_terminal_browser = FakeTerminalBrowser.install(sandbox, fake)

  def browser_env(extra = {})
    { "HC_TERMINAL_ID" => "T-own", "TERMINAL_BROWSER_DIR" => sandbox.path("dist"), "AGENT_FILES_RUN_DIR" => run_folder,
      "NODE_OPTIONS" => "--import=file://#{File.join(Sandbox::DOTFILES, 'harness/tools/agent-files/fake_cdp.mjs')}",
      "FAKE_CDP_LOG" => sandbox.path("cdp.log"), "FAKE_CDP_PRESS" => sandbox.path("press") }.merge(extra)
  end

  def add_page
    FileUtils.mkdir_p(state)
    File.write(history_file, entry(sandbox.path("work/page.html"), "ページ"))
  end

  def open_then_close(title)
    FileUtils.rm_f(%w[close page.pid url].map { File.join(fake, it) })
    run = Thread.new { agent_files(pick: title, env: browser_env) }
    wait_for { record("page.pid") }
    close_page
    expect(run.value.exit_code).to eq 0
  end

  def record(name) = (File.read(File.join(fake, name)) if File.exist?(File.join(fake, name)))
  def close_page = File.write(File.join(fake, "close"), "")
  def wait_for(seconds = 8) = Timeout.timeout(seconds) { sleep 0.02 until yield }
  def cdp_messages = File.exist?(sandbox.path("cdp.log")) ? sandbox.read("cdp.log").lines.map { JSON.parse(it) } : []

  def press(url)
    wait_for { !File.exist?(sandbox.path("press")) }
    File.write(sandbox.path("press.tmp"), url)
    File.rename(sandbox.path("press.tmp"), sandbox.path("press"))
  end

  def key_listener = Open3.capture2("pgrep", "-f", "page_keys.mjs ws://127.0.0.1:1/devtools/browser/fake").first.lines.map(&:to_i).first

  def alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end

  def report_file(name)
    sandbox.write("talk-report/#{name}.html", "<p>#{name}</p>")
    sandbox.write("talk-report/#{name}.json", JSON.generate("title" => name, "body" => "b", "page" => "#{name}.html"))
  end

  def listed = sandbox.input("fzf").lines(chomp: true).map { it.split("\t") }

  def preview_of(row)
    command = sandbox.calls("fzf").last.find { it.start_with?("--preview=") }.delete_prefix("--preview=")
    Open3.capture2("sh", "-c", command.gsub("{2}", Shellwords.escape(row[1])).gsub("{3}", Shellwords.escape(row[2]))).first.force_encoding("UTF-8")
  end

  def tmp_folder
    (@tmp_dirs ||= []) << File.realpath(Dir.mktmpdir("agent-files-test-", "/tmp"))
    @tmp_dirs.last
  end

  requirement "add でファイルを渡すと、agent-files は、日時・名前・題・開くパス・元のパスの1行を履歴に足し、開くパスを表示する" do
    it "--from が無ければ herdr-app の端末の名前を、名前が無いか hc が失敗すれば - を名前にする" do
      results = [
        agent_files("add", "--from", "wren", "plan-a.txt", "案A"),
        agent_files("add", "plan-b.txt", "案B", env: { "HC_TERMINAL_ID" => "T-own" }),
        agent_files("add", "run.log", "ログ", env: { "HC_TERMINAL_ID" => "T-unnamed" }),
        agent_files("add", "paper.pdf", "論文", env: { "HC_TERMINAL_ID" => "T-lost" }),
      ]
      names = %w[plan-a.txt plan-b.txt run.log paper.pdf]
      expect(results.map(&:exit_code)).to all(eq 0)
      expect(results.map(&:stderr)).to all(eq "")
      expect(results.map(&:stdout)).to eq names.map { "#{work}/#{it}\n" }
      expect(history.map { it[1] }).to eq %w[wren wren - -]
      expect(history.map { it[2] }).to eq %w[案A 案B ログ 論文]
      expect(history.first[0]).to match(/\A\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\z/)
      names.zip(history).each do |name, line|
        expect(line[3..4]).to eq ["#{work}/#{name}"] * 2
      end
    end
  end

  requirement "同じファイルを add すると、agent-files は、古い行を消して新しい行に置き換える" do
    it "2回目は前の行を消して、新しい行を後ろに置く" do
      agent_files("add", "plan-a.txt", "新しい")
      agent_files("add", "plan-b.txt", "B")
      agent_files("add", "plan-a.txt", "2回目")
      expect(history.map(&:size)).to all(eq 5)
      expect(history.map { it[2] }).to eq %w[B 2回目]
    end
  end

  requirement "LANG の無い環境でも、agent-files は、日本語の題を読み書きする" do
    it "LANG・LC_ALL・LC_CTYPE が無くても、日本語の題で2回足すと、2回とも成功して題が残る" do
      env = Sandbox::NO_LOCALE
      results = [agent_files("add", "plan-a.txt", "設計の案", env:), agent_files("add", "plan-b.txt", "次の案", env:)]
      expect(results.map(&:exit_code)).to all(eq(0)), results.map(&:stderr).join
      expect(history.map { it[2] }).to eq %w[設計の案 次の案]
    end
  end

  requirement "題にタブや改行があるとき、agent-files は、空白に変えて1行に保つ" do
    it "タブと改行を空白にして5つの列のままにする" do
      agent_files("add", "plan-a.txt", "題\tの\n続き")
      expect(history.size).to eq 1
      expect(history.first.size).to eq 5
      expect(history.first[2]).to eq "題 の 続き"
    end
  end

  requirement "/tmp の下のファイルを add すると、agent-files は、写しを作り、足し直すと古い写しを消す" do
    it "写しのパスを表示して元を消しても読め、足し直すと新しい写しだけを残す" do
      source = File.join(tmp_folder, "report.txt")
      File.write(source, "# 1版\n")
      first = agent_files("add", source, "報告")
      copy = first.stdout.chomp
      expect(copy).to start_with("#{reads}/").and end_with("-report.txt")
      expect(history.first[3]).to eq copy
      expect(history.first[4]).to eq source
      File.write(source, "# 2版\n")
      new_copy = agent_files("add", source, "報告").stdout.chomp
      expect(new_copy).not_to eq copy
      expect(Dir.children(reads)).to eq [File.basename(new_copy)]
      File.delete(source)
      expect(File.read(new_copy)).to eq "# 2版\n"
    end
  end

  requirement "同じ名前の別のファイルを add しても、agent-files は、写しを上書きしない" do
    it "別々のフォルダの report.txt をそれぞれの写しにする" do
      first = File.join(tmp_folder, "report.txt")
      other = File.join(tmp_folder, "other", "report.txt")
      FileUtils.mkdir_p(File.dirname(first))
      File.write(first, "# 1版\n")
      FileUtils.mkdir_p(File.dirname(other))
      File.write(other, "# 別\n")
      copy = agent_files("add", first, "A").stdout.chomp
      sleep 1.1
      other_copy = agent_files("add", other, "B").stdout.chomp
      expect(copy).not_to eq other_copy
      expect(history.map { it[3] }).to eq [copy, other_copy]
      expect(File.read(copy)).to eq "# 1版\n"
      expect(File.read(other_copy)).to eq "# 別\n"
    end
  end

  requirement "共通の CSS を読む HTML を add すると、agent-files は、CSS を中に入れた1枚の写しにする" do
    it "agent-files.css を読む link を <style> に置き換えた写しを作る" do
      sandbox.write("work/a.html", '<link rel="stylesheet" href="agent-files.css"><p>a</p>')
      copy = agent_files("add", "a.html", "A").stdout.chomp
      expect(copy).to start_with("#{reads}/").and end_with("-a.html")
      html = File.read(copy)
      expect(html).to include("<style>", "color-scheme: light dark", "<p>a</p>")
      expect(html).not_to include("agent-files.css")
    end
  end

  requirement "共通の CSS を読まない /tmp の HTML を add すると、agent-files は、手を加えずに写す" do
    it "元の HTML と同じ内容の写しを作る" do
      source = File.join(tmp_folder, "page.html")
      File.write(source, '<link href="style.css"><p>x</p>')
      copy = agent_files("add", source, "ページ").stdout.chomp
      expect(copy).to start_with("#{reads}/").and end_with("-page.html")
      expect(File.read(copy)).to eq '<link href="style.css"><p>x</p>'
    end
  end

  requirement "Markdown を add すると、agent-files は、talk の報告の本文と同じ描き方の HTML を1枚写す" do
    it "報告のページと同じ CSS で見出し・表・色付きのコードを描き、題を見出しにせず、外へ通信せずに外を読まない決まりを入れる" do
      sandbox.write("requests", "")
      markdown = "# 見本\n\n本文の1行と[資料](https://docs.example.com/a)。\n\n## 節\n\n| 列 | 中身 |\n|---|---|\n| 一 | 二 |\n\n```ruby\ndef a = 1\n```\n"
      sandbox.write("work/page.md", markdown)
      files = Dir.children(work).sort
      env = { "NODE_OPTIONS" => "--import=file://#{fake_network}", "FAKE_NETWORK_LOG" => sandbox.path("requests") }
      copy = agent_files("add", "page.md", "<b>&", env:).stdout.chomp
      html = File.read(copy)
      expect(copy).to start_with("#{reads}/").and end_with("-page.html")
      expect(html).to include(File.read(File.join(Sandbox::DOTFILES, "harness/tools/talk/style.css")), '<div class="talk-body">')
      expect(html).to include("<h1>見本</h1>", "<h2>節</h2>", "<table>", '<span style="color:var(--code-token-keyword)">def</span>',
                              'href="https://docs.example.com/a"', ">資料<")
      expect(html).to include("<title>&lt;b&gt;&amp;</title>")
      expect(html).not_to include('<h1 class="talk-title">', "<main>")
      expect(html.scan("<h1").size).to eq 1
      expect(html).to include(%(<meta http-equiv="Content-Security-Policy" content="default-src 'none';))
      expect(sandbox.read("requests")).to eq ""
      expect(Dir.children(work).sort).to eq files
    end
  end

  requirement "comark の部品の記号を使った Markdown を add すると、agent-files は、記号と属性と中の文字を文字として残す" do
    it "カードの記号・属性・中身と注記の印を消さずに文字として出す" do
      markdown = "::card-group\n:::card{title=\"カード\"}\n中身\n:::\n::\n\n> [!NOTE]\n> 注記\n"
      sandbox.write("work/parts.md", markdown)
      html = File.read(agent_files("add", "parts.md", "部品").stdout.chomp)
      expect(html).to include("::card-group", ":::card{title=&quot;カード&quot;}", "中身", ":::", "[!NOTE]", "注記")
      expect(html).not_to include("<svg")
    end
  end

  requirement "mermaid の fence と HTML のタグがある Markdown を add すると、agent-files は、図を描かず文字として出す" do
    it "fence の中の文をコードとして出し、HTML のタグを文字のままにする" do
      markdown = "```mermaid\nflowchart LR\n  A --> B\n```\n\n<div id=\"x\">タグ</div>\n"
      sandbox.write("work/raw.md", markdown)
      html = File.read(agent_files("add", "raw.md", "生").stdout.chomp)
      expect(html).to include(%(<pre><code class="language-mermaid">flowchart LR), "A --&gt; B", "&lt;div id=&quot;x&quot;&gt;タグ&lt;/div&gt;")
      expect(html).not_to include("<svg", '<div id="x">')
    end
  end

  requirement "先頭の列が「場所」の表がある Markdown を add すると、agent-files は、場所のファイルを読まず表のまま出す" do
    it "無いファイルの行があっても失敗せず、表をそのまま書く" do
      markdown = "| 場所 | 何を |\n|---|---|\n| missing.rb:1 | 入口 |\n"
      sandbox.write("work/places.md", markdown)
      result = agent_files("add", "places.md", "場所")
      expect(result.exit_code).to eq(0), result.stderr
      html = File.read(result.stdout.chomp)
      expect(html).to include("<table>", "missing.rb:1", "入口")
      expect(html).not_to include("<details", "読む順", "data-talk-places")
    end
  end

  requirement "描く部品が入っていない場合、agent-files は、入れるためのコマンドを出して失敗する" do
    it "部品の無い置き場の agent-files で Markdown を add すると、mise のコマンドを出して写しを作らない" do
      copy = sandbox.folder("copy/harness/tools")
      %w[talk lib].each { FileUtils.cp_r(File.join(Sandbox::DOTFILES, "harness/tools", it), copy) }
      FileUtils.mkdir_p(File.join(copy, "agent-files"))
      Dir.children(File.join(Sandbox::DOTFILES, "harness/tools/agent-files")).reject { it == "render" }.each do |entry|
        FileUtils.cp_r(File.join(Sandbox::DOTFILES, "harness/tools/agent-files", entry), File.join(copy, "agent-files", entry))
      end
      sandbox.write("work/page.md", "# 題\n")
      result = sandbox.run([File.join(copy, "agent-files/agent-files"), "add", "page.md", "題"],
                           env: { "XDG_STATE_HOME" => state, "TALK_ROOT" => talk_root, "HC_TERMINAL_ID" => nil }, chdir: work)
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("markdown-exit", "mise -C #{sandbox.path('copy')} run agent-files-render")
      expect(history).to eq []
    end
  end

  requirement "履歴が200行を超えたら、agent-files は、古い行と古い行の写しを消す" do
    it "201行目を足すと、いちばん古い行と、古い行の写しが消える" do
      old_copy = sandbox.write("state/reads/old.md", "# 古い\n")
      lines = ["2026-12-01 00:00\t-\t最初\t#{old_copy}\t/tmp/old.md\n"] +
              (1..199).map { |i| "2026-12-01 00:00\t-\t埋め#{i}\t/tmp/f#{i}\t/tmp/f#{i}\n" }
      File.write(history_file, lines.join)
      agent_files("add", "plan-b.txt", "最後")
      expect(history.size).to eq 200
      expect(history.last[2]).to eq "最後"
      expect(history.none? { it[2] == "最初" }).to be true
      expect(File.exist?(old_copy)).to be false
    end
  end

  requirement "別々のファイルを同時に足しても、agent-files は、行も写しも1つも失わない" do
    it "add と from-reply で10個を同時に足すと、写しを作る Markdown 5つと作らない文書5つの行と写しが全部残る" do
      files = (1..10).map { sandbox.write("work/n#{it}.#{it.odd? ? 'md' : 'txt'}", "# 題#{it}\n本文\n") }
      runs = files.each_with_index.map do |file, index|
        Thread.new do
          if index.even?
            run_agent_files("add", file, "題#{index + 1}")
          else
            run_agent_files("from-reply", input: JSON.generate("last_assistant_message" => file))
          end
        end
      end.map(&:value)
      expect(runs.map(&:exit_code)).to all(eq 0)
      expect(history.map { it[4] }).to match_array(files)
      expect(history.map { it[3] }).to all(satisfy { File.file?(it) })
      copied = history.select { it[3] != it[4] }
      expect(copied.size).to eq 5
      expect(Dir.children(reads)).to match_array(copied.map { File.basename(it[3]) })
      expect(Dir.children(state).grep(/\.tmp\z/)).to be_empty
    end
  end

  requirement "返事のファイルを足すのに失敗しても、agent-files は、残りを足し、失敗を標準エラーに1行出す" do
    it "読めないファイルの後ろのファイルは足され、標準エラーは1行になる" do
      bad = sandbox.write("work/bad.md", "# 題\n")
      File.chmod(0o000, bad)
      good = sandbox.path("work/plan-b.txt")
      result = reply("#{bad}\n#{good}")
      expect(result.exit_code).to eq 0
      expect(result.stdout).to eq ""
      expect(result.stderr.lines.size).to eq 1
      expect(history.map { it[4] }).to eq [good]
    end
  end

  requirement "履歴を書き換えるとき、agent-files は、書きかけの履歴を残さず、リンクと権限を保つ" do
    it "履歴がリンクなら、リンク先を置き換えて、リンクを残し、権限を変えない" do
      real = sandbox.write("elsewhere/reads.tsv", "")
      File.chmod(0o600, real)
      FileUtils.mkdir_p(state)
      File.symlink(real, history_file)
      agent_files("add", "plan-b.txt", "案B")
      expect(File.symlink?(history_file)).to be true
      expect(File.read(real)).to include("案B")
      expect(File.stat(real).mode & 0o777).to eq 0o600
      expect(Dir.children(File.dirname(real)).grep(/\.tmp\z/)).to be_empty
    end
  end

  requirement "一覧に、agent-files は、新しい順に、経過・名前・種類・題を並べる" do
    it "新しい順に題と種類と名前を並べ、選ばずに閉じると失敗で終わる" do
      plan_a = sandbox.path("work/plan-a.txt")
      plan_b = sandbox.path("work/plan-b.txt")
      page = sandbox.path("work/page.html")
      FileUtils.mkdir_p(state)
      File.write(history_file, entry(plan_a, "案A", from: "wren", time: "2026-12-01 09:00") +
                                  "2026-12-01 09:00\t-\t4列の行\t#{plan_a}\n" +
                                  entry(plan_b, "案B", from: "moss", time: (Time.now - 300).strftime("%Y-%m-%d %H:%M")) +
                                  entry(page, "ページ", time: (Time.now - 120).strftime("%Y-%m-%d %H:%M")))
      result = agent_files
      rows = sandbox.input("fzf").lines(chomp: true).map { it.split("\t") }
      expect(rows.map { it[3] }).to eq %w[ページ 案B 案A]
      expect(rows.map { it[2] }).to eq [page, plan_b, plan_a]
      expect(rows.map { it[0] }.zip(%w[html moss 12/01])).to all(satisfy { |cell, part| cell.include?(part) })
      expect(result.exit_code).to eq 1
    end
  end

  requirement "ファイルが消えているとき、agent-files は、一覧に（消えた）を付け、選ぶと理由を表示して失敗する" do
    it "消えたファイルに印を付け、選ぶと理由を1行出して失敗する" do
      plan_a = sandbox.path("work/plan-a.txt")
      FileUtils.mkdir_p(state)
      File.write(history_file, entry(plan_a, "案A"))
      File.delete(plan_a)
      result = agent_files(pick: "案A")
      expect(sandbox.input("fzf")).to include("（消えた）")
      expect(result.exit_code).to eq 1
      expect(result.stderr).to eq "agent-files: the file is gone: #{plan_a}\n"
      expect(sandbox.calls("nvim") + sandbox.calls("open")).to be_empty
    end
  end

  requirement "画像を選ぶと、agent-files は、herdr-app の中ではプレビューを出させ、外では open で開く" do
    it "herdr-app の中では画面の無い nvim を、外では open を画像のパスで呼ぶ" do
      shot = sandbox.path("work/shot.png")
      FileUtils.mkdir_p(state)
      File.write(history_file, entry(shot, "画像"))
      agent_files(pick: "画像", env: { "HC_TERMINAL_ID" => "T-own" })
      agent_files(pick: "画像")
      expect(sandbox.calls("nvim")).to eq [["--headless", "-R", "-c", "HerdrPreview", "-c", "qa!", shot]]
      expect(sandbox.calls("open")).to eq [[shot]]
    end
  end

  requirement "terminal-browser が無い場合、agent-files は、ページをいつものブラウザで開く" do
    it "描いた Markdown を herdr-app の中で選ぶと、写しのパスで open を呼ぶ" do
      agent_files("add", "note.md", "ノート")
      copy = history.first[3]
      agent_files(pick: "ノート", env: { "HC_TERMINAL_ID" => "T-own" })
      expect(sandbox.calls("open")).to eq [[copy]]
      expect(sandbox.calls("nvim")).to be_empty
    end
  end

  requirement "herdr の外で打つと、agent-files は、ページをいつものブラウザで開く" do
    it "terminal-browser があっても HTML は open で開き、terminal-browser を起こさない" do
      install_terminal_browser
      page = sandbox.path("work/page.html")
      FileUtils.mkdir_p(state)
      File.write(history_file, entry(page, "ページ"))
      agent_files(pick: "ページ", env: browser_env("HC_TERMINAL_ID" => nil))
      expect(sandbox.calls("open")).to eq [[page]]
      expect(record("daemon.pid")).to be nil
    end
  end

  requirement "画像と PDF の行で Enter を押すと、agent-files は、今と同じ物で開く" do
    it "terminal-browser がある herdr-app の中でも、PDF は open で、画像は画面の無い nvim で開く" do
      install_terminal_browser
      paper = sandbox.path("work/paper.pdf")
      shot = sandbox.path("work/shot.png")
      FileUtils.mkdir_p(state)
      File.write(history_file, entry(paper, "論文", time: "2026-12-18 11:57") + entry(shot, "画像"))
      agent_files(pick: "論文", env: browser_env)
      agent_files(pick: "画像", env: browser_env)
      expect(sandbox.calls("open")).to eq [[paper]]
      expect(sandbox.calls("nvim")).to eq [["--headless", "-R", "-c", "HerdrPreview", "-c", "qa!", shot]]
      expect(record("daemon.pid")).to be nil
    end
  end

  requirement "報告・HTML・Markdown の行で Enter を押すと、agent-files は、ページを terminal-browser で開く" do
    it "3種類の行のどれでも、ページの file の URL を terminal-browser で開き、open を呼ばない" do
      install_terminal_browser
      sandbox.write("work/page 日本.html", "<p>x</p>")
      agent_files("add", "page 日本.html", "ページ")
      agent_files("add", "note.md", "ノート")
      report("20261218-115800", title: "開く報告")
      { "ページ" => "#{work}/page%20%E6%97%A5%E6%9C%AC.html", "ノート" => history.last[3],
        "開く報告" => "#{talk_root}/dotfiles/20261218-115800.html" }.each do |title, path|
        open_then_close(title)
        expect(record("url")).to eq "file://#{path}"
      end
      expect(sandbox.calls("open")).to be_empty
    end
  end

  requirement "ページを閉じると、agent-files は、起こした terminal-browser の仕組みを残さずに終わる" do
    it "常駐とページとキーを待つプロセスを止めて、終了コード0で終わる" do
      install_terminal_browser
      add_page
      run = Thread.new { agent_files(pick: "ページ", env: browser_env) }
      wait_for { record("page.pid") && key_listener }
      pids = [record("daemon.pid").to_i, record("page.pid").to_i, key_listener]
      close_page
      expect(run.value.exit_code).to eq 0
      expect(pids.select { alive?(it) }).to eq []
    end
  end

  requirement "報告・HTML・Markdown の行で Ctrl+O を押すと、agent-files は、ページをいつものブラウザで開く" do
    it "terminal-browser を起こさず、ページのパスで open を呼ぶ" do
      install_terminal_browser
      add_page
      sandbox.fake_command("fzf", reads_input: true, picks: "ページ", then_ruby: 'puts "", "ctrl-o"')
      run_agent_files(env: browser_env)
      expect(sandbox.calls("fzf").last).to include("--bind=ctrl-o:print(ctrl-o)+accept")
      expect(sandbox.calls("open")).to eq [["#{work}/page.html"]]
      expect(record("daemon.pid")).to be nil
    end
  end

  requirement "ページの表示中にブラウザへ送るキーを押すと、agent-files は、同じページをブラウザで開く" do
    it "ページに足したキーから届いた URL で open を呼び、file と http でない URL では呼ばない" do
      install_terminal_browser
      add_page
      run = Thread.new { agent_files(pick: "ページ", env: browser_env) }
      wait_for { cdp_messages.any? { it["method"] == "Page.addScriptToEvaluateOnNewDocument" } }
      binding = cdp_messages.find { it["method"] == "Runtime.addBinding" }
      script = cdp_messages.find { it["method"] == "Page.addScriptToEvaluateOnNewDocument" }
      expect([binding["sessionId"], binding.dig("params", "executionContextName")]).to eq ["S1", script.dig("params", "worldName")]
      expect(script.dig("params", "source")).to include(binding.dig("params", "name"), 'event.key !== "o"', "event.ctrlKey")
      press("javascript:alert(1)")
      press("file://#{work}/next.html")
      wait_for { sandbox.calls("open").any? }
      close_page
      run.value
      expect(sandbox.calls("open")).to eq [["file://#{work}/next.html"]]
    end
  end

  requirement "ブラウザへ送る操作が失敗した場合、agent-files は、ページを閉じた後に理由を出して失敗する" do
    def fail_while_open(press:)
      add_page
      run = Thread.new { agent_files(pick: "ページ", env: browser_env) }
      wait_for { cdp_messages.any? { it["method"] == "Page.addScriptToEvaluateOnNewDocument" } }
      press(press)
      wait_for { File.size?(File.join(ENV.fetch("HOME"), ".cache/agent-files/terminal-browser/companion.log")) }
      close_page
      run.value
    end

    it "キーを待つ口が切れたら、理由を出して終了コード1で終わる" do
      install_terminal_browser
      result = fail_while_open(press: "drop")
      expect([result.exit_code, result.stderr]).to eq [1, "agent-files: terminal-browser の操作の口が切れました\n"]
      expect(sandbox.calls("open")).to be_empty
    end

    it "open が失敗したら、開けなかった URL を出して終了コード1で終わる" do
      install_terminal_browser
      sandbox.fake_command("open", exit_code: 1)
      result = fail_while_open(press: "file://#{work}/next.html")
      expect([result.exit_code, result.stderr]).to eq [1, "agent-files: ブラウザで開けません: file://#{work}/next.html\n"]
    end
  end

  requirement "報告の窓が開いていても agent-files はページを開き、報告の窓のページは今までどおり動く" do
    it "talk show の間に agent-files を開いて閉じ、talk turn でページを替えられる" do
      install_terminal_browser
      add_page
      talk_run = Dir.mktmpdir("talk-run-", "/tmp")
      (@tmp_dirs ||= []) << talk_run
      talk_fake = sandbox.folder("talk-fake")
      env = browser_env("TALK_RUN_DIR" => talk_run, "FAKE_TERMINAL_BROWSER" => talk_fake)
      talk = File.join(Sandbox::DOTFILES, "harness/tools/talk/talk")
      shown = report_file("r1")
      talk_show = Thread.new { sandbox.run([talk, "show", shown], env:) }
      wait_for { File.exist?(File.join(talk_fake, "page.pid")) }
      turn = -> { sandbox.run([talk, "turn", report_file("r2")], env:).exit_code }
      agent_page = Thread.new { agent_files(pick: "ページ", env: browser_env) }
      wait_for { record("page.pid") }
      expect(turn.()).to eq 0
      helper = File.read(File.join(talk_fake, "helper.pid")).to_i
      close_page
      expect(agent_page.value.exit_code).to eq 0
      expect(sandbox.calls("open")).to be_empty
      expect(alive?(helper)).to be true
      expect(alive?(File.read(File.join(talk_fake, "daemon.pid")).to_i)).to be true
      expect(turn.()).to eq 0
      File.write(File.join(talk_fake, "close"), "")
      expect(talk_show.value.exit_code).to eq 0
    end
  end

  requirement "別の agent-files がページを開いている場合、agent-files は、理由を出してブラウザで開く" do
    it "2つ目は常駐を起こさず open を呼び、1つ目は開いたまま" do
      install_terminal_browser
      add_page
      first = Thread.new { agent_files(pick: "ページ", env: browser_env) }
      wait_for { record("page.pid") }
      daemon = record("daemon.pid")
      second = run_agent_files(env: browser_env)
      expect(second.stderr).to eq "agent-files: 前に開いたページがまだ閉じていません。ブラウザで開きます\n"
      expect(sandbox.calls("open")).to eq [["#{work}/page.html"]]
      expect([record("daemon.pid"), alive?(daemon.to_i)]).to eq [daemon, true]
      close_page
      first.value
    end
  end

  requirement "一覧の下に、agent-files は、Enter と Ctrl+O で何が起きるかを出す" do
    it "端末の中で開ける時と開けない時で、案内を変える" do
      add_page
      agent_files(env: browser_env)
      outside = sandbox.calls("fzf").last.grep(/\A--footer=/).first
      install_terminal_browser
      agent_files(env: browser_env)
      inside = sandbox.calls("fzf").last.grep(/\A--footer=/).first
      expect(outside).to include("Enter / Ctrl+O browser")
      expect(inside).to include("Enter terminal  Ctrl+O browser")
    end
  end

  requirement "ほかの種類を選ぶと、agent-files は、herdr-app の中でも外でも nvim で読むだけで開く" do
    it "herdr-app の中でログを、外で文書を選ぶと、nvim -R をそのパスで呼ぶ" do
      log = sandbox.path("work/run.log")
      plan_b = sandbox.path("work/plan-b.txt")
      FileUtils.mkdir_p(state)
      File.write(history_file, entry(log, "ログ", time: "2026-12-18 11:57") + entry(plan_b, "案B"))
      agent_files(pick: "ログ", env: { "HC_TERMINAL_ID" => "T-own" })
      agent_files(pick: "案B")
      expect(sandbox.calls("nvim")).to eq [["-R", log], ["-R", plan_b]]
    end
  end

  requirement "履歴が空のとき、agent-files は、足し方を表示して失敗する" do
    it "履歴が無ければ理由を1行出して失敗する" do
      result = agent_files
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("agent-files: nothing yet")
    end
  end

  requirement "add で無いファイルを渡すか、引数が足りないか、知らない操作のとき、agent-files は、理由か使い方の1行を表示して失敗する" do
    it "無いファイルは理由を、引数不足と知らない操作は使い方を1行で出す" do
      missing = agent_files("add", "nothing.md", "題")
      short = agent_files("add", "plan-a.txt")
      unknown = agent_files("bogus")
      expect(missing.exit_code).to eq 1
      expect(missing.stderr).to eq "agent-files: no such file: #{sandbox.path('work/nothing.md')}\n"
      expect(short.exit_code).to eq 1
      expect(short.stderr.lines.size).to eq 1
      expect(short.stderr).to include("usage: agent-files")
      expect(unknown.exit_code).to eq 1
      expect(unknown.stderr).to eq short.stderr
    end
  end

  requirement "返事の絶対パスの行を、agent-files は、from-reply で題を決めて履歴に足す" do
    it "素の行と - の行とバッククォートの行を足し、Markdown は見出し、HTML は title、ほかはファイル名を題にする" do
      sandbox.write("work/titled.html", "<title> 設計の  案 </title><p>本文</p>")
      plan_a = sandbox.path("work/plan-a.txt")
      note = sandbox.path("work/note.md")
      page = sandbox.path("work/page.html")
      titled = sandbox.path("work/titled.html")
      result = reply("結果です。\n#{plan_a}\n- #{note}\n`#{page}`\n#{titled}")
      expect(result.stdout).to eq ""
      expect(result.stderr).to eq ""
      expect(history.map { it[1] }).to eq %w[- - - -]
      expect(history.map { it[2] }).to eq ["plan-a.txt", "本文", "page.html", "設計の 案"]
      expect(history.map { it[4] }).to eq [plan_a, note, page, titled]
      expect(history[1][3]).to start_with("#{reads}/").and end_with("-note.html")
    end
  end

  requirement "履歴にあるファイルが返事にあると、agent-files は、写しが古いか消えた時だけ題と名前を保って足し直す" do
    it "写しが新しければ何もせず、写しより元が新しければ題と名前を保って写しを置き換え、写しが消えていれば作り直し、写しの無いファイルは足し直さない" do
      note = sandbox.path("work/note.md")
      plan_a = sandbox.path("work/plan-a.txt")
      agent_files("add", "--from", "wren", "note.md", "手で付けた題")
      agent_files("add", "--from", "wren", "plan-a.txt", "手で付けた題")
      old_copy = history[0][3]
      before = File.read(history_file)
      reply("#{note}\n#{plan_a}")
      expect(File.read(history_file)).to eq before
      File.utime(Time.new(2030, 12, 1), Time.new(2030, 12, 1), note, plan_a)
      reply("#{note}\n#{plan_a}")
      new_copy = history[1][3]
      expect(history.map { it[1..4] }).to eq [
        ["wren", "手で付けた題", plan_a, plan_a],
        ["wren", "手で付けた題", new_copy, note],
      ]
      expect(new_copy).not_to eq old_copy
      expect(Dir.children(reads)).to eq [File.basename(new_copy)]
      File.delete(new_copy)
      reply(note)
      replaced = history[1][3]
      expect(File.file?(replaced)).to be true
      expect(history[1][1..4]).to eq ["wren", "手で付けた題", replaced, note]
    end
  end

  requirement "返事の中のコードブロックや文の途中のパスや相対パスや無いファイルやフォルダや写しを、agent-files は、from-reply で足さない" do
    it "コードブロックと文中のパスと相対パスと無いファイルとフォルダと写しのパスは足さず、何も表示しない" do
      copy = agent_files("add", "note.md", "題").stdout.chomp
      before = File.read(history_file)
      plan_a = sandbox.path("work/plan-a.txt")
      plan_b = sandbox.path("work/plan-b.txt")
      result = reply("```\n#{plan_a}\n```\n見たのは #{plan_b} です\nwork/plan-b.txt\n#{sandbox.path('work/nothing.md')}\n#{work}\n#{copy}")
      expect(result.stdout).to eq ""
      expect(result.stderr).to eq ""
      expect(File.read(history_file)).to eq before
    end
  end

  requirement "返事にパスが無いか返事が空のとき、agent-files は、from-reply で何も足さず何も表示しない" do
    it "パスの無い返事と last_assistant_message の無い JSON で何も出さず履歴も作らない" do
      first = reply("完了しました。")
      second = run_agent_files("from-reply", input: "{}")
      expect([first.exit_code, second.exit_code]).to eq [0, 0]
      expect([first.stdout, first.stderr, second.stdout, second.stderr]).to all(eq "")
      expect(history).to be_empty
    end
  end

  requirement "一覧を開くと、agent-files は、見せたファイルと報告を、新しい順の1つの一覧に並べる" do
    it "space が違う報告も、ファイルの間に時刻の順で混ぜる" do
      FileUtils.mkdir_p(state)
      File.write(history_file, entry(sandbox.path("work/plan-a.txt"), "古いファイル", time: "2026-12-01 09:00") +
                                  entry(sandbox.path("work/plan-b.txt"), "新しいファイル", time: "2026-12-03 09:00"))
      report("20261202-090000", title: "間の報告", at: "2026-12-02T09:00:00+09:00")
      report("20261204-090000", title: "新しい報告", space: "toypo-api", at: "2026-12-04T09:00:00+09:00")
      agent_files
      expect(listed.map { it[3] }).to eq %w[新しい報告 新しいファイル 間の報告 古いファイル]
    end

    it "同じ分の中でも、space をまたいで秒の順に並べる" do
      FileUtils.mkdir_p(state)
      File.write(history_file, entry(sandbox.path("work/plan-a.txt"), "30秒のファイル", time: "2026-12-01 09:00:30"))
      report("20261201-090050", title: "50秒の報告", space: "aaa", at: "2026-12-01T09:00:50+09:00")
      report("20261201-090010", title: "10秒の報告", space: "bbb", at: "2026-12-01T09:00:10+09:00")
      report("20261201-090040", title: "40秒の報告", space: "ccc", at: "2026-12-01T09:00:40+09:00")
      agent_files
      expect(listed.map { it[3] }).to eq %w[50秒の報告 40秒の報告 30秒のファイル 10秒の報告]
    end
  end

  requirement "報告の行に、agent-files は、書いた時刻・space の名前・種類 report・報告の題を出す" do
    it "書いてから5分の報告の行に、5m と space の名前と report と題を出す" do
      report("20261218-115800", title: "確かめた\t結果", space: "toypo-api", at: (Time.now - 300).iso8601)
      agent_files
      cells = listed.first[0].gsub(/\e\[\d+m/, "").split
      expect(cells).to eq %w[5m toypo-api report 確かめた 結果]
    end
  end

  requirement "報告の行を選んでいる間、agent-files は、報告の .md の中身を右に出す" do
    it "ページでなく .md の文字を出す" do
      report("20261218-115800", title: "題", markdown: "# 題\n\n本文の行\n")
      agent_files
      expect(preview_of(listed.first)).to eq "# 題\n\n本文の行\n"
    end
  end

  requirement "報告の行で Enter を押すと、agent-files は、報告のページを開く" do
    it "herdr-app の中でも、ページのパスで open を呼ぶ" do
      report("20261218-115800", title: "開く報告")
      agent_files(pick: "開く報告", env: { "HC_TERMINAL_ID" => "T-own" })
      expect(sandbox.calls("open")).to eq [["#{talk_root}/dotfiles/20261218-115800.html"]]
    end
  end

  requirement "報告に .md が無い場合、agent-files は、ページの文字を右に出す" do
    it "タグと style を除いたページの文字を出す" do
      report("20261218-115800", title: "題", page: "<style>p{}</style><p>ページの本文</p>\n", markdown: nil)
      agent_files
      expect(preview_of(listed.first)).to eq "ページの本文\n"
    end

    it "ページの文字参照は、元の文字にして出す" do
      report("20261218-115800", title: "題", page: "<p>&lt;a&gt; &amp; &quot;b&quot; &#39;c&#39; &#x3C;d &amp;lt;</p>\n", markdown: nil)
      agent_files
      expect(preview_of(listed.first)).to eq %(<a> & "b" 'c' <d &lt;\n)
    end
  end

  requirement "報告にページが無い場合、agent-files は、報告を一覧に出さない" do
    it "ページのある報告だけを並べる" do
      report("20261218-115800", title: "ページあり")
      report("20261218-115801", title: "ページなし", page: nil)
      agent_files
      expect(listed.map { it[3] }).to eq %w[ページあり]
    end
  end

  requirement "報告の置き場が無い場合、agent-files は、見せたファイルだけを今までどおり並べる" do
    it "置き場のフォルダが無くても、ファイルを並べて何も警告しない" do
      agent_files("add", "plan-a.txt", "案A")
      result = agent_files
      expect(listed.map { it[3] }).to eq %w[案A]
      expect(result.stderr).to eq ""
    end
  end

  requirement "読めない報告が混ざっている場合、agent-files は、読めない報告だけを飛ばす" do
    it "壊れた JSON、項目の無い JSON、権限の無い報告、権限の無い space を飛ばして、読める報告を並べる" do
      report("20261218-115800", title: "読める")
      { "20261218-115801" => "{", "20261218-115802" => "{}", "20261218-115803" => "[]", "20261218-115806" => "null",
        "20261218-115807" => %({"title":"時刻が変","at":"きのう"}) }.each do |name, json|
        report(name, title: "壊れ")
        sandbox.write("talk/dotfiles/#{name}.json", json)
      end
      File.chmod(0o000, report("20261218-115804", title: "権限なし"))
      report("20261218-115805", title: "閉じた space", space: "closed")
      File.chmod(0o000, "#{talk_root}/closed")
      result = agent_files
      File.chmod(0o755, "#{talk_root}/closed")
      expect(listed.map { it[3] }).to eq %w[読める]
      expect(result.stderr).to eq ""
    end
  end

  requirement "見せたファイルが1件も無く報告がある場合、agent-files は、報告だけを並べる" do
    it "履歴が無くても、報告を並べて失敗の理由を出さない" do
      report("20261218-115800", title: "報告だけ")
      result = agent_files(pick: "報告だけ")
      expect(listed.map { it[3] }).to eq %w[報告だけ]
      expect(result.stderr).to eq ""
    end
  end

  requirement "報告があっても、agent-files は、add と from-reply で報告を履歴に書かない" do
    it "ファイルを足した履歴には、足したファイルの行だけがある" do
      report("20261218-115800", title: "報告")
      agent_files("add", "plan-a.txt", "案A")
      reply(sandbox.path("work/plan-b.txt"))
      expect(history.map { it[2] }).to eq %w[案A plan-b.txt]
    end
  end

  requirement "--help を付けると、agent-files は、Enter・Ctrl+O・ページからブラウザへ送るキーを書く" do
    it "使い方に3つのキーの説明がある" do
      expect(agent_files("--help").stdout).to include("Enter opens it", "Ctrl+O in the list", "Ctrl+O on")
    end
  end

  requirement "--help を付けると、agent-files は、報告も一覧に出ることを書く" do
    it "使い方に talk の報告の説明がある" do
      expect(agent_files("--help").stdout).to include("the talk reports", "Reports of every space")
    end
  end
end
