require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }
  after { Array(@tmp_dirs).each { FileUtils.rm_rf(it) } }

  let(:state) { sandbox.folder("state") }
  let(:work) { sandbox.folder("work") }
  let(:history_file) { File.join(state, "reads.tsv") }
  let(:reads) { File.join(state, "reads") }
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
    full_env = { "XDG_STATE_HOME" => state, "HC_TERMINAL_ID" => nil, "COLUMNS" => "120" }.merge(env)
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
      expect(history.first[0]).to match(/\A\d{4}-\d{2}-\d{2} \d{2}:\d{2}\z/)
      names.zip(history).each do |name, line|
        expect(line[3..4]).to eq ["#{work}/#{name}"] * 2
      end
    end
  end

  requirement "同じファイルを add すると、agent-files は、古い行を消して新しい行に置き換える" do
    it "元のパスの列が無い古い行も同じファイルの行としてまとめ、2回目は新しい側を後ろに置く" do
      plan_a = sandbox.path("work/plan-a.txt")
      FileUtils.mkdir_p(state)
      File.write(history_file, "2026-12-01 09:00\t-\t古い\t#{plan_a}\n")
      agent_files("add", "plan-a.txt", "新しい")
      expect(history.map { [it[2], it[4]] }).to eq [["新しい", plan_a]]
      agent_files("add", "plan-b.txt", "B")
      agent_files("add", "plan-a.txt", "2回目")
      expect(history.map(&:size)).to all(eq 5)
      expect(history.map { it[2] }).to eq %w[B 2回目]
    end
  end

  requirement "LANG の無い環境でも、agent-files は、日本語の題を読み書きする" do
    it "LANG・LC_ALL・LC_CTYPE が無くても、日本語の題で2回足すと、2回とも成功して題が残る" do
      env = { "LANG" => nil, "LC_ALL" => nil, "LC_CTYPE" => nil }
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

  requirement "comark の Markdown を add すると、agent-files は、図と部品を描き、題をエスケープした、外を読まない HTML を写す" do
    it "Mermaid の図と部品を描き、リンクは残し、外へ通信せず、外を読まない決まりと、エスケープした題を入れる" do
      sandbox.write("requests", "")
      markdown = "# 見本\n\n本文の1行と[資料](https://docs.example.com/a)。\n\n::card-group\n:::card{title=\"カード\"}\n中身\n:::\n::\n\n```mermaid\nflowchart LR\n  A --> B\n```\n"
      sandbox.write("work/page.md", markdown)
      files = Dir.children(work).sort
      env = { "NODE_OPTIONS" => "--import=file://#{fake_network}", "FAKE_NETWORK_LOG" => sandbox.path("requests") }
      copy = agent_files("add", "page.md", "見本", env:).stdout.chomp
      html = File.read(copy)
      expect(html).to include("<svg", "<title>見本</title>", "color-scheme: light dark", 'href="https://docs.example.com/a"', ">資料<")
      expect(html).not_to include("<img")
      expect(html).to include(%(<meta http-equiv="Content-Security-Policy" content="default-src 'none';))
      expect(sandbox.read("requests")).to eq ""
      expect(Dir.children(work).sort).to eq files
      escaped = agent_files("add", "note.md", "<b>&").stdout.chomp
      expect(File.read(escaped)).to include("<title>&lt;b&gt;&amp;</title>")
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
      expect(sandbox.calls("nvim")).to eq [["--headless", "-R", "-c", "lua require('features.preview').toggle()", "-c", "qa!", shot]]
      expect(sandbox.calls("open")).to eq [[shot]]
    end
  end

  requirement "描いた Markdown を選ぶと、agent-files は、写しの HTML を open で開く" do
    it "herdr-app の中でも、写しのパスで open を呼ぶ" do
      agent_files("add", "note.md", "ノート")
      copy = history.first[3]
      agent_files(pick: "ノート", env: { "HC_TERMINAL_ID" => "T-own" })
      expect(sandbox.calls("open")).to eq [[copy]]
      expect(sandbox.calls("nvim")).to be_empty
    end
  end

  requirement ".mdx を選ぶと、agent-files は、herdr-app の中でプレビューを出させ、外では nvim で開く" do
    it "herdr-app の中では画面の無い nvim を、外では nvim -R を .mdx のパスで呼ぶ" do
      mdx = sandbox.write("work/note.mdx", "# MDX\n")
      agent_files("add", "note.mdx", "MDX")
      agent_files(pick: "MDX", env: { "HC_TERMINAL_ID" => "T-own" })
      agent_files(pick: "MDX")
      expect(sandbox.calls("nvim")).to eq [
        ["--headless", "-R", "-c", "lua require('features.preview').toggle()", "-c", "qa!", mdx],
        ["-R", mdx],
      ]
    end
  end

  requirement "HTML と PDF を選ぶと、agent-files は、herdr-app の中でも外でも open で開く" do
    it "herdr-app の中で HTML を、外で PDF を選ぶと、open をそのパスで呼ぶ" do
      page = sandbox.path("work/page.html")
      paper = sandbox.path("work/paper.pdf")
      FileUtils.mkdir_p(state)
      File.write(history_file, entry(page, "ページ", time: "2026-12-18 11:57") + entry(paper, "論文"))
      agent_files(pick: "ページ", env: { "HC_TERMINAL_ID" => "T-own" })
      agent_files(pick: "論文")
      expect(sandbox.calls("open")).to eq [[page], [paper]]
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
end
