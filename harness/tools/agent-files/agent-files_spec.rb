require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "../lib/fake_terminal_browser"
require "open3"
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
    sandbox.fake_command("open")
    { "plan-a.txt" => "# 案A\n", "plan-b.txt" => "# 案B\n", "run.log" => "log\n",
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

  def key_listener = Open3.capture2("pgrep", "-f", "page_keys.mjs ws://127.0.0.1:1/devtools/browser/fake").first.lines.map(&:to_i).first

  def alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end

  def listed = sandbox.input("fzf").lines(chomp: true).map { it.split("\t") }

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
  end

  requirement "報告の行で Enter を押すと、agent-files は、報告のページを開く" do
    it "herdr-app の中でも、ページのパスで open を呼ぶ" do
      report("20261218-115800", title: "開く報告")
      agent_files(pick: "開く報告", env: { "HC_TERMINAL_ID" => "T-own" })
      expect(sandbox.calls("open")).to eq [["#{talk_root}/dotfiles/20261218-115800.html"]]
    end
  end
end
