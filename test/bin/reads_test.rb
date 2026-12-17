require "minitest/autorun"
require_relative "../support/bin_tool_sandbox"

describe "reads" do
  let(:sandbox) { BinToolSandbox.new }
  after { sandbox.cleanup }

  let(:state) { sandbox.folder("state") }
  let(:plan_a) { sandbox.write("work/plan-a.txt", "# 案A\n") }
  let(:plan_b) { sandbox.write("work/plan-b.txt", "# 案B\n") }

  def reads(*args, fzf_picks: nil, in_a_herdr_pane: false, columns: "120")
    sandbox.fake_command("fzf", reads_input: true, picks: fzf_picks)
    sandbox.fake_command("nvim")
    env = { "XDG_STATE_HOME" => state, "HC_TERMINAL_ID" => in_a_herdr_pane ? "T-own" : nil, "COLUMNS" => columns }
    sandbox.run([File.join(BinToolSandbox::BIN, "reads"), *args], env:, chdir: sandbox.work_dir)
  end

  def pick_the_file(name, text, in_a_herdr_pane:)
    sandbox.write("work/#{name}", text)
    reads("add", name, name)
    reads(fzf_picks: name, in_a_herdr_pane:)
  end

  def history = File.readlines(File.join(state, "reads.tsv"), chomp: true).map { it.split("\t") }
  def menu = sandbox.fzf_input.lines(chomp: true)
  def plain_menu = menu.map { it.gsub(/\e\[[\d;]*m/, "") }

  describe "add" do
    it "日時・名前・題・絶対パスを1行足す" do
      plan_a
      result = reads("add", "--from", "wren", "plan-a.txt", "読む場所の案")

      assert_equal 0, result.exit_code, result.output
      time, from, title, path = history.first
      assert_match(/\A\d{4}-\d\d-\d\d \d\d:\d\d\z/, time)
      assert_equal ["wren", "読む場所の案", plan_a], [from, title, path]
      assert_equal "#{plan_a}\n", result.stdout
    end

    it "同じファイルをもう一度足すと、古い行を消して下（新しい側）に置く" do
      plan_a && plan_b
      reads("add", "plan-a.txt", "1回目")
      reads("add", "plan-b.txt", "B")
      reads("add", "plan-a.txt", "2回目")

      assert_equal [["B", plan_b], ["2回目", plan_a]], history.map { [it[2], it[3]] }
    end

    describe "/tmp の下のファイル" do
      let(:tmp) { Dir.mktmpdir("reads-test-", "/tmp") }
      let(:report) { File.join(tmp, "report.txt").tap { File.write(it, "# 1版\n") } }
      after { FileUtils.rm_rf(tmp) }

      it "写しのパスと元のパスを残す（元が消えても読める）" do
        result = reads("add", report, "報告")
        real_report = File.realpath(report)
        File.delete(report)

        path, source = history.first.values_at(3, 4)
        assert_match(%r{\A#{state}/reads/\d{8}-\d{6}-\d{3}-report\.txt\z}, path)
        assert_equal "# 1版\n", File.read(path)
        assert_equal real_report, source
        assert_equal "#{path}\n", result.stdout, "写しのパスを出す（PR の artifact に付ける時に使う）"
      end

      it "足し直すと1行のまま新しい写しになり、古い写しは消える" do
        reads("add", report, "1回目")
        first_copy = history.first[3]
        File.write(report, "# 2版\n")
        reads("add", report, "2回目")

        assert_equal ["2回目"], history.map { it[2] }
        assert_equal "# 2版\n", File.read(history.first[3])
        refute File.exist?(first_copy)
      end

      it "同じ名前の別のファイルは、写しを上書きしない" do
        other = File.join(FileUtils.mkdir_p(File.join(tmp, "other")).first, "report.txt")
        File.write(other, "# 別\n")
        reads("add", report, "A")
        reads("add", other, "B")

        assert_equal ["# 1版\n", "# 別\n"], history.map { File.read(it[3]) }
      end
    end

    describe "HTML" do
      let(:tmp) { File.realpath(Dir.mktmpdir("reads-test-", "/tmp")) }
      after { FileUtils.rm_rf(tmp) }

      def put(relative, text = relative)
        File.join(tmp, relative).tap do |file|
          FileUtils.mkdir_p(File.dirname(file))
          File.write(file, text)
        end
      end

      def copy_text = File.read(history.first[3])

      it "reads.css を読む HTML は、共通の CSS を <style> で中に入れた1枚にして写す" do
        page = put("site/page.html", %(<title>x</title>\n<link rel="stylesheet" href="reads.css">\n<p>本文</p>))
        reads("add", page, "ページ")

        assert_equal File.join(state, "reads"), File.dirname(history.first[3])
        assert_includes copy_text, "<style>#{File.read(File.join(BinToolSandbox::BIN, 'reads.css'))}</style>"
        refute_match(/reads\.css/, copy_text)
        assert_includes copy_text, "<p>本文</p>"
      end

      it "シングルクォートや引用符なしの href でも CSS を入れる" do
        put("a.html", "<link href='reads.css'>")
        put("b.html", "<link rel=stylesheet href=reads.css>")
        %w[a b].each { reads("add", File.join(tmp, "#{it}.html"), it) }

        history.each { assert_includes File.read(it[3]), "--bg:" }
      end

      it "CSS を読まない /tmp の HTML は、そのまま写す（同じフォルダのファイルは写さない）" do
        page = put("site/page.html", %(<link href="style.css"><p>x</p>))
        put("site/style.css")
        reads("add", page, "ページ")

        assert_equal File.read(page), copy_text
        assert_equal %w[page.html], Dir.children(File.dirname(history.first[3])).map { it.sub(/\A[\d-]+/, "") }.map { it.delete_prefix("-") }
      end

      it "足し直すと古い写しは消える" do
        page = put("site/page.html", %(<link href="reads.css">))
        reads("add", page, "1回目")
        first_copy = history.first[3]
        reads("add", page, "2回目")

        refute File.exist?(first_copy)
        assert_equal 1, history.size
      end
    end

    describe "comark の Markdown" do
      let(:tmp) { File.realpath(Dir.mktmpdir("reads-test-", "/tmp")) }
      after { FileUtils.rm_rf(tmp) }

      let(:page) do
        File.join(tmp, "page.md").tap do
          File.write(it, <<~MD)
            # 見本

            本文の1行。

            ::card-group
            :::card{title="カード"}
            中身
            :::
            ::

            ```mermaid
            flowchart LR
              A --> B
            ```
          MD
        end
      end

      it "部品と Mermaid を描いた、外のファイルを読まない1枚の HTML にして写す" do
        result = reads("add", page, "見本")

        assert_equal 0, result.exit_code, result.output
        copy = history.first[3]
        assert_match(%r{\A#{state}/reads/\d{8}-\d{6}-\d{3}-page\.html\z}, copy)
        html = File.read(copy)
        assert_includes html, "<title>見本</title>"
        assert_includes html, "<svg"
        assert_includes html, File.read(File.join(BinToolSandbox::BIN, "reads.css"))
        markup = html.gsub(%r{<(script|style)\b.*?</\1>}m, "")
        assert_empty markup.scan(/\s(?:href|src)\s*=\s*["']?(?!#)[^"'\s>]*/i), "外のファイルを読んでいる"
        assert_equal File.realpath(page), history.first[4]
      end

      it "/tmp の外の md も写して描く（元のパスは md のまま。足し直すと1行）" do
        skip "一時フォルダが /tmp の下" if sandbox.root.start_with?(File.realpath("/tmp") + "/")
        outside = sandbox.write("work/doc.md", "# 外\n")
        reads("add", outside, "1回目")
        reads("add", outside, "2回目")

        assert_equal ["2回目"], history.map { it[2] }
        assert_equal outside, history.first[4]
        assert_match(/\.html\z/, history.first[3])
      end

      it "題の HTML 記号はエスケープする" do
        reads("add", page, "<b>&")

        assert_includes File.read(history.first[3]), "<title>&lt;b&gt;&amp;</title>"
      end
    end

    it "元のパスの列が無い古い行も読めて、同じファイルを足すと1行になる" do
      plan_a
      FileUtils.mkdir_p(state)
      File.write(File.join(state, "reads.tsv"), "2026-12-01 00:00\t-\t古い\t#{plan_a}\n")
      reads("add", "plan-a.txt", "新しい")

      assert_equal ["新しい"], history.map { it[2] }
    end

    it "200行を超えたら古い行を落とし、落ちた行の写しも消す" do
      plan_b
      first_copy = sandbox.write("state/reads/old.md", "# 古い\n")
      File.write(File.join(state, "reads.tsv"), "2026-12-01 00:00\t-\t最初\t#{first_copy}\t/tmp/old.md\n")
      lines = (1..199).map { "2026-12-01 00:00\t-\t埋め#{it}\t#{plan_b}#{it}\n" }
      File.write(File.join(state, "reads.tsv"), File.read(File.join(state, "reads.tsv")) + lines.join)

      reads("add", "plan-b.txt", "最後")

      assert_equal 200, history.size
      assert_equal "最後", history.last[2]
      refute File.exist?(first_copy)
    end

    it "題のタブと改行は空白にする（1行1件の区切りを守る）" do
      plan_a
      reads("add", "plan-a.txt", "題\tの\n続き")

      assert_equal "題 の 続き", history.first[2]
    end

    it "無いファイルは足さずに 1 で終わる" do
      result = reads("add", "nothing.md", "題")

      assert_equal 1, result.exit_code
      assert_match(/no such file/, result.stderr)
    end

    it "題が無ければ使い方の1行を出して 1 で終わる" do
      plan_a
      result = reads("add", "plan-a.txt")

      assert_equal 1, result.exit_code
      assert_match(/\Areads: usage:/, result.stderr)
    end
  end

  it "reads.css を読む HTML は、/tmp の外でも写して共通の CSS を中に入れる" do
    skip "一時フォルダが /tmp の下" if sandbox.root.start_with?(File.realpath("/tmp") + "/")
    sandbox.write("work/page.html", %(<link href="reads.css">))
    reads("add", "page.html", "ページ")

    path, source = history.first.values_at(3, 4)
    assert_equal sandbox.path("work/page.html"), source
    assert_includes File.read(path), "<style>"
  end

  describe "引数なし" do
    before do
      plan_a && plan_b
      reads("add", "--from", "wren", "plan-a.txt", "案A")
      reads("add", "--from", "moss", "plan-b.txt", "案B")
    end

    it "fzf に新しい順で、経過・名前・題を並べ、パスはタブの後ろに隠す" do
      reads

      assert_equal 2, menu.size
      assert_match(%r{\A\d+s +moss +txt +案B\t#{plan_b}\t#{plan_b}\t案B\z}, plain_menu[0])
      assert_match(/\A\d+s +wren +txt +案A\t/, plain_menu[1])
      assert_includes sandbox.calls("fzf").first, "--with-nth=1"
    end

    it "すべての行に、元のファイルの拡張子を種類として出す（見出しにも kind）" do
      reads("add", sandbox.write("work/shot.png", "png"), "画像")
      reads("add", sandbox.write("work/page.html", "<p>x</p>"), "ページ")

      reads

      assert_match(/画像\t/, plain_menu.find { it.include?("画像") })
      assert_match(/ png +画像\t/, plain_menu.find { it.include?("画像") })
      assert_match(/ html +ページ\t/, plain_menu.find { it.include?("ページ") })
      assert_match(/ txt +案A\t/, plain_menu.find { it.include?("案A") })
      assert_match(/when +from +kind +title/, sandbox.calls("fzf").first.find { it.start_with?("--header=") }.gsub(/\e\[\d+m/, ""))
    end

    it "種類ごとに色を変える" do
      reads("add", sandbox.write("work/shot.png", "png"), "画像")
      reads("add", sandbox.write("work/page.html", "<p>x</p>"), "ページ")

      reads

      assert_match(/\e\[32mpng /, menu.find { it.include?("画像") })
      assert_match(/\e\[33mhtml/, menu.find { it.include?("ページ") })
    end

    it "中身の枠の見出しに題を出す" do
      reads

      options = sandbox.calls("fzf").first
      assert_equal "案B", menu[0].split("\t")[3]
      assert_includes options.find { it.start_with?("--bind=") }, "transform-preview-label(printf ' %s ' {4})"
    end

    it "中身には、HTML のタグを除いた文を出す（Markdown は元の md の頭）" do
      html = sandbox.write("work/page.html", "<style>p{}</style><h1>見出し</h1>\n<p>本文</p>")
      reads("add", html, "ページ")
      reads

      command = sandbox.calls("fzf").first.find { it.start_with?("--preview=") }.delete_prefix("--preview=")
      shown = sandbox.run(["sh", "-c", command.sub("{3}", "'#{html}'").sub("{2}", "'#{html}'")]).stdout

      assert_equal "見出し\n本文", shown.strip
    end

    it "100桁より狭いペインでは、中身を隠して始める" do
      %w[80 120].each { |columns| reads(columns:) }

      narrow, wide = sandbox.calls("fzf").map { |options| options.find { it.start_with?("--preview-window=") } }
      assert_equal "--preview-window=right,50%,rounded,hidden", narrow
      assert_equal "--preview-window=right,50%,rounded", wide
    end

    it "消えたファイルには（消えた）を付け、選んでも開かずに 1 で終わる" do
      File.delete(plan_a)

      result = reads(fzf_picks: "案A")

      assert_includes menu[1], "（消えた）"
      assert_equal 1, result.exit_code
      assert_empty sandbox.calls("nvim")
    end

    it "herdr-app の中では、画面の無い nvim で preview.lua のプレビューを出させて終える" do
      shot = sandbox.write("work/shot.png", "png")
      reads("add", shot, "画像")
      reads(fzf_picks: "画像", in_a_herdr_pane: true)

      assert_equal [["--headless", "-R", "-c", "lua require('features.preview').toggle()", "-c", "qa!", shot]], sandbox.calls("nvim")
    end

    it "comark の Markdown は HTML になるので、選ぶと open で開く" do
      sandbox.write("work/note.md", "# 本文\n")
      reads("add", "note.md", "ノート")
      reads(fzf_picks: "ノート", in_a_herdr_pane: true)

      assert_equal [".html"], sandbox.calls("open").map { File.extname(it.last) }
      assert_empty sandbox.calls("nvim")
    end

    it "herdr-app の外では、nvim で読むだけで開く" do
      reads(fzf_picks: "案B")

      assert_equal [["-R", plan_b]], sandbox.calls("nvim")
    end

    it "HTML と PDF は、herdr-app の中でも外でも open で開く" do
      pick_the_file("page.HTML", "<p>", in_a_herdr_pane: true)
      pick_the_file("paper.pdf", "%PDF", in_a_herdr_pane: false)

      assert_equal %w[page.HTML paper.pdf], sandbox.calls("open").map { File.basename(it.last) }
      assert_empty sandbox.calls("nvim")
    end

    it "herdr-app の中では、preview.lua が描ける拡張子をすべてプレビューに回す" do
      preview_lua = File.read(File.join(Sandbox::DOTFILES, "nvim/.config/nvim/lua/features/preview.lua"))
      kinds = preview_lua[/local KINDS = \{(.*?)\}/m, 1].scan(/(\w+) = true/).flatten
      refute_empty kinds

      previewed = kinds - %w[md markdown] # md・markdown は reads add が HTML に描くので、プレビューには回らない
      previewed.each { pick_the_file("x.#{it}", "x", in_a_herdr_pane: true) }

      assert_equal previewed.size, sandbox.calls("nvim").count { it.first == "--headless" }
    end

    it "ほかの拡張子は、herdr-app の中でも nvim で読むだけで開く" do
      pick_the_file("run.log", "log", in_a_herdr_pane: true)

      assert_equal ["-R"], sandbox.calls("nvim").last[0...-1]
    end

    it "herdr-app の外では、画像は open で開く" do
      pick_the_file("shot.png", "png", in_a_herdr_pane: false)

      assert_equal ["shot.png"], sandbox.calls("open").map { File.basename(it.last) }
    end

    it "fzf を閉じたら、何も開かずに終わる" do
      reads

      assert_empty sandbox.calls("nvim")
    end
  end

  it "履歴が空なら、足し方を言って 1 で終わる" do
    result = reads

    assert_equal 1, result.exit_code
    assert_match(/reads add/, result.stderr)
  end

  it "--help は使い方を stdout に出して 0 で終わる" do
    result = reads("--help")

    assert_equal 0, result.exit_code
    assert_match(/\Areads - .*\nusage:/, result.stdout)
  end
end
