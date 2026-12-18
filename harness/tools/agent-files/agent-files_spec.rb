require_relative "../../spec_helper"
require_relative "../../../test/support/agent_files_sandbox"

RSpec.part do
  let(:sandbox) { AgentFilesSandbox.new }
  after { sandbox.cleanup }

  let(:state) { sandbox.folder("state") }
  let(:plan_a) { sandbox.write("work/plan-a.txt", "# 案A\n") }
  let(:plan_b) { sandbox.write("work/plan-b.txt", "# 案B\n") }

  def agent_files(*args, fzf_picks: nil, in_a_herdr_pane: false, columns: "120")
    sandbox.fake_command("fzf", reads_input: true, picks: fzf_picks)
    sandbox.fake_command("nvim")
    env = { "XDG_STATE_HOME" => state, "HC_TERMINAL_ID" => in_a_herdr_pane ? "T-own" : nil, "COLUMNS" => columns }
    sandbox.run([AgentFilesSandbox::AGENT_FILES, *args], env:, chdir: sandbox.work_dir)
  end

  def pick_the_file(name, text, in_a_herdr_pane:)
    sandbox.write("work/#{name}", text)
    agent_files("add", name, name)
    agent_files(fzf_picks: name, in_a_herdr_pane:)
  end

  def history = File.readlines(File.join(state, "reads.tsv"), chomp: true).map { it.split("\t") }
  def menu = sandbox.fzf_input.lines(chomp: true)
  def plain_menu = menu.map { it.gsub(/\e\[[\d;]*m/, "") }
  def real_tmp = File.realpath("/tmp")
  def inside_tmp? = sandbox.root.start_with?(real_tmp + "/")

  requirement "見せたファイルを、新しい順の履歴に1ファイル1行で残す（履歴の場所と形は変わらない）" do
    it "日時・名前・題・絶対パスを1行足す" do
      plan_a
      result = agent_files("add", "--from", "wren", "plan-a.txt", "読む場所の案")

      expect(result.exit_code).to eq(0), result.output
      time, from, title, path = history.first
      expect(time).to match(/\A\d{4}-\d\d-\d\d \d\d:\d\d\z/)
      expect([from, title, path]).to eq ["wren", "読む場所の案", plan_a]
      expect(result.stdout).to eq "#{plan_a}\n"
    end

    it "同じファイルをもう一度足すと、古い行を消して下（新しい側）に置く" do
      plan_a && plan_b
      agent_files("add", "plan-a.txt", "1回目")
      agent_files("add", "plan-b.txt", "B")
      agent_files("add", "plan-a.txt", "2回目")

      expect(history.map { [it[2], it[3]] }).to eq [["B", plan_b], ["2回目", plan_a]]
    end

    it "元のパスの列が無い古い行も読めて、同じファイルを足すと1行になる" do
      plan_a
      FileUtils.mkdir_p(state)
      File.write(File.join(state, "reads.tsv"), "2026-12-01 00:00\t-\t古い\t#{plan_a}\n")
      agent_files("add", "plan-a.txt", "新しい")

      expect(history.map { it[2] }).to eq ["新しい"]
    end

    it "200行を超えたら古い行を落とし、落ちた行の写しも消す" do
      plan_b
      first_copy = sandbox.write("state/reads/old.md", "# 古い\n")
      File.write(File.join(state, "reads.tsv"), "2026-12-01 00:00\t-\t最初\t#{first_copy}\t/tmp/old.md\n")
      lines = (1..199).map { "2026-12-01 00:00\t-\t埋め#{it}\t#{plan_b}#{it}\n" }
      File.write(File.join(state, "reads.tsv"), File.read(File.join(state, "reads.tsv")) + lines.join)

      agent_files("add", "plan-b.txt", "最後")

      expect(history.size).to eq 200
      expect(history.last[2]).to eq "最後"
      expect(File.exist?(first_copy)).to be false
    end

    it "題のタブと改行は空白にする（1行1件の区切りを守る）" do
      plan_a
      agent_files("add", "plan-a.txt", "題\tの\n続き")

      expect(history.first[2]).to eq "題 の 続き"
    end
  end

  requirement "/tmp の下のファイルは、再起動で消えても読める写しにする" do
    let(:tmp) { Dir.mktmpdir("agent-files-test-", "/tmp") }
    let(:report) { File.join(tmp, "report.txt").tap { File.write(it, "# 1版\n") } }
    after { FileUtils.rm_rf(tmp) }

    it "写しのパスと元のパスを残す（元が消えても読める）" do
      result = agent_files("add", report, "報告")
      real_report = File.realpath(report)
      File.delete(report)

      path, source = history.first.values_at(3, 4)
      expect(path).to match(%r{\A#{state}/reads/\d{8}-\d{6}-\d{3}-report\.txt\z})
      expect(File.read(path)).to eq "# 1版\n"
      expect(source).to eq real_report
      expect(result.stdout).to eq("#{path}\n"), "写しのパスを出す（PR の artifact に付ける時に使う）"
    end

    it "足し直すと1行のまま新しい写しになり、古い写しは消える" do
      agent_files("add", report, "1回目")
      first_copy = history.first[3]
      File.write(report, "# 2版\n")
      agent_files("add", report, "2回目")

      expect(history.map { it[2] }).to eq ["2回目"]
      expect(File.read(history.first[3])).to eq "# 2版\n"
      expect(File.exist?(first_copy)).to be false
    end

    it "同じ名前の別のファイルは、写しを上書きしない" do
      other = File.join(FileUtils.mkdir_p(File.join(tmp, "other")).first, "report.txt")
      File.write(other, "# 別\n")
      agent_files("add", report, "A")
      agent_files("add", other, "B")

      expect(history.map { File.read(it[3]) }).to eq ["# 1版\n", "# 別\n"]
    end
  end

  requirement "共通の CSS を読む HTML は、外のファイルを読まない1枚にして写す" do
    let(:tmp) { File.realpath(Dir.mktmpdir("agent-files-test-", "/tmp")) }
    after { FileUtils.rm_rf(tmp) }

    def put(relative, text = relative)
      File.join(tmp, relative).tap do |file|
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, text)
      end
    end

    def copy_text = File.read(history.first[3])

    it "agent-files.css を読む HTML は、共通の CSS を <style> で中に入れた1枚にして写す" do
      page = put("site/page.html", %(<title>x</title>\n<link rel="stylesheet" href="agent-files.css">\n<p>本文</p>))
      agent_files("add", page, "ページ")

      expect(File.dirname(history.first[3])).to eq File.join(state, "reads")
      expect(copy_text).to include("<style>#{File.read(AgentFilesSandbox::CSS)}</style>")
      expect(copy_text).not_to match(/agent-files\.css/)
      expect(copy_text).to include("<p>本文</p>")
    end

    it "シングルクォートや引用符なしの href でも CSS を入れる" do
      put("a.html", "<link href='agent-files.css'>")
      put("b.html", "<link rel=stylesheet href=agent-files.css>")
      %w[a b].each { agent_files("add", File.join(tmp, "#{it}.html"), it) }

      history.each { expect(File.read(it[3])).to include("--bg:") }
    end

    it "CSS を読まない /tmp の HTML は、そのまま写す（同じフォルダのファイルは写さない）" do
      page = put("site/page.html", %(<link href="style.css"><p>x</p>))
      put("site/style.css")
      agent_files("add", page, "ページ")

      expect(copy_text).to eq File.read(page)
      expect(Dir.children(File.dirname(history.first[3])).map { it.sub(/\A[\d-]+/, "") }.map { it.delete_prefix("-") }).to eq %w[page.html]
    end

    it "足し直すと古い写しは消える" do
      page = put("site/page.html", %(<link href="agent-files.css">))
      agent_files("add", page, "1回目")
      first_copy = history.first[3]
      agent_files("add", page, "2回目")

      expect(File.exist?(first_copy)).to be false
      expect(history.size).to eq 1
    end

    it "/tmp の外でも、CSS を読む HTML は写して共通の CSS を中に入れる" do
      skip "一時フォルダが /tmp の下" if inside_tmp?
      sandbox.write("work/page.html", %(<link href="agent-files.css">))
      agent_files("add", "page.html", "ページ")

      path, source = history.first.values_at(3, 4)
      expect(source).to eq sandbox.path("work/page.html")
      expect(File.read(path)).to include("<style>")
    end
  end

  requirement "comark の Markdown は、描いてから、外のファイルを読まない1枚の HTML にして写す" do
    let(:tmp) { File.realpath(Dir.mktmpdir("agent-files-test-", "/tmp")) }
    after { FileUtils.rm_rf(tmp) }

    let(:markdown) { ["\#", " 見本\n\n本文の1行。\n\n::card-group\n:::card{title=\"カード\"}\n中身\n:::\n::\n\n```mermaid\nflowchart LR\n  A --> B\n```\n"].join }
    let(:page) { File.join(tmp, "page.md").tap { File.write(it, markdown) } }

    it "部品と Mermaid を描いた、外のファイルを読まない1枚の HTML にして写す" do
      result = agent_files("add", page, "見本")

      expect(result.exit_code).to eq(0), result.output
      copy = history.first[3]
      expect(copy).to match(%r{\A#{state}/reads/\d{8}-\d{6}-\d{3}-page\.html\z})
      html = File.read(copy)
      expect(html).to include("<title>見本</title>")
      expect(html).to include("<svg")
      expect(html).to include(File.read(AgentFilesSandbox::CSS))
      markup = html.gsub(%r{<(script|style)\b.*?</\1>}m, "")
      expect(markup.scan(/\s(?:href|src)\s*=\s*["']?(?!#)[^"'\s>]*/i)).to be_empty, "外のファイルを読んでいる"
      expect(history.first[4]).to eq File.realpath(page)
    end

    it "/tmp の外の md も写して描く（元のパスは md のまま。足し直すと1行）" do
      skip "一時フォルダが /tmp の下" if inside_tmp?
      outside = sandbox.write("work/doc.md", "# 外\n")
      agent_files("add", outside, "1回目")
      agent_files("add", outside, "2回目")

      expect(history.map { it[2] }).to eq ["2回目"]
      expect(history.first[4]).to eq outside
      expect(history.first[3]).to match(/\.html\z/)
    end

    it "題の HTML 記号はエスケープする" do
      agent_files("add", page, "<b>&")

      expect(File.read(history.first[3])).to include("<title>&lt;b&gt;&amp;</title>")
    end
  end

  requirement "一覧は新しい順で、見ただけでどれを開くか選べる" do
    before do
      plan_a && plan_b
      agent_files("add", "--from", "wren", "plan-a.txt", "案A")
      agent_files("add", "--from", "moss", "plan-b.txt", "案B")
    end

    it "fzf に新しい順で、経過・名前・題を並べ、パスはタブの後ろに隠す" do
      agent_files

      expect(menu.size).to eq 2
      expect(plain_menu[0]).to match(%r{\A\d+s +moss +txt +案B\t#{plan_b}\t#{plan_b}\t案B\z})
      expect(plain_menu[1]).to match(/\A\d+s +wren +txt +案A\t/)
      expect(sandbox.calls("fzf").first).to include("--with-nth=1")
    end

    it "すべての行に、元のファイルの拡張子を種類として出す（見出しにも kind）" do
      agent_files("add", sandbox.write("work/shot.png", "png"), "画像")
      agent_files("add", sandbox.write("work/page.html", "<p>x</p>"), "ページ")

      agent_files

      expect(plain_menu.find { it.include?("画像") }).to match(/ png +画像\t/)
      expect(plain_menu.find { it.include?("ページ") }).to match(/ html +ページ\t/)
      expect(plain_menu.find { it.include?("案A") }).to match(/ txt +案A\t/)
      expect(sandbox.calls("fzf").first.find { it.start_with?("--header=") }.gsub(/\e\[\d+m/, "")).to match(/when +from +kind +title/)
    end

    it "種類ごとに色を変える" do
      agent_files("add", sandbox.write("work/shot.png", "png"), "画像")
      agent_files("add", sandbox.write("work/page.html", "<p>x</p>"), "ページ")

      agent_files

      expect(menu.find { it.include?("画像") }).to match(/\e\[32mpng /)
      expect(menu.find { it.include?("ページ") }).to match(/\e\[33mhtml/)
    end

    it "中身の枠の見出しに題を出す" do
      agent_files

      options = sandbox.calls("fzf").first
      expect(menu[0].split("\t")[3]).to eq "案B"
      expect(options.find { it.start_with?("--bind=") }).to include("transform-preview-label(printf ' %s ' {4})")
    end

    it "中身には、HTML のタグを除いた文を出す（Markdown は元の md の頭）" do
      html = sandbox.write("work/page.html", "<style>p{}</style><h1>見出し</h1>\n<p>本文</p>")
      agent_files("add", html, "ページ")
      agent_files

      command = sandbox.calls("fzf").first.find { it.start_with?("--preview=") }.delete_prefix("--preview=")
      shown = sandbox.run(["sh", "-c", command.sub("{3}", "'#{html}'").sub("{2}", "'#{html}'")]).stdout

      expect(shown.strip).to eq "見出し\n本文"
    end

    it "100桁より狭いペインでは、中身を隠して始める" do
      %w[80 120].each { |columns| agent_files(columns:) }

      narrow, wide = sandbox.calls("fzf").map { |options| options.find { it.start_with?("--preview-window=") } }
      expect(narrow).to eq "--preview-window=right,50%,rounded,hidden"
      expect(wide).to eq "--preview-window=right,50%,rounded"
    end

    it "消えたファイルには（消えた）を付け、選んでも開かずに 1 で終わる" do
      File.delete(plan_a)

      result = agent_files(fzf_picks: "案A")

      expect(menu[1]).to include("（消えた）")
      expect(result.exit_code).to eq 1
      expect(sandbox.calls("nvim")).to be_empty
    end
  end

  requirement "選んだファイルは、居る場所と種類に合う方法で開く" do
    before do
      plan_a && plan_b
      agent_files("add", "--from", "wren", "plan-a.txt", "案A")
      agent_files("add", "--from", "moss", "plan-b.txt", "案B")
    end

    it "herdr-app の中では、画面の無い nvim で preview.lua のプレビューを出させて終える" do
      shot = sandbox.write("work/shot.png", "png")
      agent_files("add", shot, "画像")
      agent_files(fzf_picks: "画像", in_a_herdr_pane: true)

      expect(sandbox.calls("nvim")).to eq [["--headless", "-R", "-c", "lua require('features.preview').toggle()", "-c", "qa!", shot]]
    end

    it "comark の Markdown は HTML になるので、選ぶと open で開く" do
      sandbox.write("work/note.md", "# 本文\n")
      agent_files("add", "note.md", "ノート")
      agent_files(fzf_picks: "ノート", in_a_herdr_pane: true)

      expect(sandbox.calls("open").map { File.extname(it.last) }).to eq [".html"]
      expect(sandbox.calls("nvim")).to be_empty
    end

    it "herdr-app の外では、nvim で読むだけで開く" do
      agent_files(fzf_picks: "案B")

      expect(sandbox.calls("nvim")).to eq [["-R", plan_b]]
    end

    it "HTML と PDF は、herdr-app の中でも外でも open で開く" do
      pick_the_file("page.HTML", "<p>", in_a_herdr_pane: true)
      pick_the_file("paper.pdf", "%PDF", in_a_herdr_pane: false)

      expect(sandbox.calls("open").map { File.basename(it.last) }).to eq %w[page.HTML paper.pdf]
      expect(sandbox.calls("nvim")).to be_empty
    end

    it "herdr-app の中では、preview.lua が描ける拡張子をすべてプレビューに回す" do
      preview_lua = File.read(File.join(Sandbox::DOTFILES, "nvim/.config/nvim/lua/features/preview.lua"))
      kinds = preview_lua[/local KINDS = \{(.*?)\}/m, 1].scan(/(\w+) = true/).flatten
      expect(kinds).not_to be_empty

      previewed = kinds - %w[md markdown] # md・markdown は agent-files add が HTML に描くので、プレビューには回らない
      previewed.each { pick_the_file("x.#{it}", "x", in_a_herdr_pane: true) }

      expect(sandbox.calls("nvim").count { it.first == "--headless" }).to eq previewed.size
    end

    it "ほかの拡張子は、herdr-app の中でも nvim で読むだけで開く" do
      pick_the_file("run.log", "log", in_a_herdr_pane: true)

      expect(sandbox.calls("nvim").last[0...-1]).to eq ["-R"]
    end

    it "herdr-app の外では、画像は open で開く" do
      pick_the_file("shot.png", "png", in_a_herdr_pane: false)

      expect(sandbox.calls("open").map { File.basename(it.last) }).to eq ["shot.png"]
    end

    it "fzf を閉じたら、何も開かずに終わる" do
      agent_files

      expect(sandbox.calls("nvim")).to be_empty
    end
  end

  requirement "使い方を間違えたら、何も足さずに止まる" do
    it "無いファイルは足さずに 1 で終わる" do
      result = agent_files("add", "nothing.md", "題")

      expect(result.exit_code).to eq 1
      expect(result.stderr).to match(/no such file/)
    end

    it "題が無ければ使い方の1行を出して 1 で終わる" do
      plan_a
      result = agent_files("add", "plan-a.txt")

      expect(result.exit_code).to eq 1
      expect(result.stderr).to match(/\Aagent-files: usage:/)
    end

    it "履歴が空なら、足し方を言って 1 で終わる" do
      result = agent_files

      expect(result.exit_code).to eq 1
      expect(result.stderr).to match(/agent-files add/)
    end

    it "--help は使い方を stdout に出して 0 で終わる" do
      result = agent_files("--help")

      expect(result.exit_code).to eq 0
      expect(result.stdout.lines.first).to include("the files agents showed")
      expect(result.stdout).to match(/\Aagent-files - .*\nusage:/)
    end
  end
end
