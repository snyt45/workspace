require "minitest/autorun"
require_relative "../support/bin_tool_sandbox"

describe "reads" do
  let(:sandbox) { BinToolSandbox.new }
  after { sandbox.cleanup }

  let(:state) { sandbox.folder("state") }
  let(:plan_a) { sandbox.write("work/plan-a.md", "# 案A\n") }
  let(:plan_b) { sandbox.write("work/plan-b.md", "# 案B\n") }

  def reads(*args, fzf_picks: nil, in_a_herdr_pane: false)
    sandbox.fake_command("fzf", reads_input: true, picks: fzf_picks)
    sandbox.fake_command("nvim")
    env = { "XDG_STATE_HOME" => state, "HC_TERMINAL_ID" => in_a_herdr_pane ? "T-own" : nil }
    sandbox.run([File.join(BinToolSandbox::BIN, "reads"), *args], env:, chdir: sandbox.work_dir)
  end

  def pick_the_file(name, text, in_a_herdr_pane:)
    sandbox.write("work/#{name}", text)
    reads("add", name, name)
    reads(fzf_picks: name, in_a_herdr_pane:)
  end

  def history = File.readlines(File.join(state, "reads.tsv"), chomp: true).map { it.split("\t") }
  def menu = sandbox.fzf_input.lines(chomp: true)

  describe "add" do
    it "日時・名前・題・絶対パスを1行足す" do
      plan_a
      result = reads("add", "--from", "wren", "plan-a.md", "読む場所の案")

      assert_equal 0, result.exit_code, result.output
      time, from, title, path = history.first
      assert_match(/\A\d{4}-\d\d-\d\d \d\d:\d\d\z/, time)
      assert_equal ["wren", "読む場所の案", plan_a], [from, title, path]
    end

    it "同じファイルをもう一度足すと、古い行を消して下（新しい側）に置く" do
      plan_a && plan_b
      reads("add", "plan-a.md", "1回目")
      reads("add", "plan-b.md", "B")
      reads("add", "plan-a.md", "2回目")

      assert_equal [["B", plan_b], ["2回目", plan_a]], history.map { [it[2], it[3]] }
    end

    describe "/tmp の下のファイル" do
      let(:tmp) { Dir.mktmpdir("reads-test-", "/tmp") }
      let(:report) { File.join(tmp, "report.md").tap { File.write(it, "# 1版\n") } }
      after { FileUtils.rm_rf(tmp) }

      it "写しのパスと元のパスを残す（元が消えても読める）" do
        reads("add", report, "報告")
        real_report = File.realpath(report)
        File.delete(report)

        path, source = history.first.values_at(3, 4)
        assert_match(%r{\A#{state}/reads/\d{8}-\d{6}-\d{3}-report\.md\z}, path)
        assert_equal "# 1版\n", File.read(path)
        assert_equal real_report, source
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
        other = File.join(FileUtils.mkdir_p(File.join(tmp, "other")).first, "report.md")
        File.write(other, "# 別\n")
        reads("add", report, "A")
        reads("add", other, "B")

        assert_equal ["# 1版\n", "# 別\n"], history.map { File.read(it[3]) }
      end
    end

    describe "/tmp の下の HTML" do
      let(:tmp) { File.realpath(Dir.mktmpdir("reads-test-", "/tmp")) }
      after { FileUtils.rm_rf(tmp) }

      def put(relative, text = relative)
        File.join(tmp, relative).tap do |file|
          FileUtils.mkdir_p(File.dirname(file))
          File.write(file, text)
        end
      end

      def copied = Dir.glob("**/*", base: File.dirname(history.first[3])).select { File.file?(File.join(File.dirname(history.first[3]), it)) }.sort

      it "相対パスで読む同じフォルダの中のファイルを、同じ並びで写す" do
        %w[site/style.css site/js/app.js site/img/図.png site/unlinked.css].each { put(it) }
        page = put("site/page.html", <<~HTML)
          <link rel="stylesheet" href="style.css?v=2">
          <script src='./js/app.js'></script>
          <img alt="x" src="img/%E5%9B%B3.png#a">
          <img src=missing.png>
        HTML
        reads("add", page, "ページ")

        assert_equal %w[img/図.png js/app.js page.html style.css], copied
      end

      it "外の URL とフォルダの外は写さない" do
        outside = put("outside.css")
        put("site/https:/example.com/a.css")
        FileUtils.ln_s(outside, File.join(tmp, "site/link.css"))
        page = put("site/page.html", <<~HTML)
          <link href="https://example.com/a.css"><link href="#{outside}"><link href="../outside.css">
          <link href="link.css"><img src="data:image/png;base64,AAAA">
        HTML
        reads("add", page, "ページ")

        assert_equal %w[page.html], copied
      end

      it "reads.css を読む HTML には、共通の CSS を写しの隣に置く" do
      page = put("site/page.html", %(<link rel="stylesheet" href="reads.css">))
      reads("add", page, "ページ")

      assert_equal File.read(File.join(BinToolSandbox::BIN, "reads.css")), File.read(File.join(File.dirname(history.first[3]), "reads.css"))
    end

    it "同じフォルダに自分の reads.css があれば、そちらを写す" do
      put("site/reads.css", "body {}")
      page = put("site/page.html", %(<link href="reads.css">))
      reads("add", page, "ページ")

      assert_equal "body {}", File.read(File.join(File.dirname(history.first[3]), "reads.css"))
    end

    it "足し直すと古い写しはフォルダごと消える" do
        put("site/style.css")
        page = put("site/page.html", %(<link href="style.css">))
        reads("add", page, "1回目")
        first_folder = File.dirname(history.first[3])
        reads("add", page, "2回目")

        refute File.exist?(first_folder)
        assert_equal %w[page.html style.css], copied
      end
    end

    it "元のパスの列が無い古い行も読めて、同じファイルを足すと1行になる" do
      plan_a
      FileUtils.mkdir_p(state)
      File.write(File.join(state, "reads.tsv"), "2026-12-01 00:00\t-\t古い\t#{plan_a}\n")
      reads("add", "plan-a.md", "新しい")

      assert_equal ["新しい"], history.map { it[2] }
    end

    it "200行を超えたら古い行を落とし、落ちた行の写しも消す" do
      plan_b
      first_copy = sandbox.write("state/reads/old.md", "# 古い\n")
      File.write(File.join(state, "reads.tsv"), "2026-12-01 00:00\t-\t最初\t#{first_copy}\t/tmp/old.md\n")
      lines = (1..199).map { "2026-12-01 00:00\t-\t埋め#{it}\t#{plan_b}#{it}\n" }
      File.write(File.join(state, "reads.tsv"), File.read(File.join(state, "reads.tsv")) + lines.join)

      reads("add", "plan-b.md", "最後")

      assert_equal 200, history.size
      assert_equal "最後", history.last[2]
      refute File.exist?(first_copy)
    end

    it "題のタブと改行は空白にする（1行1件の区切りを守る）" do
      plan_a
      reads("add", "plan-a.md", "題\tの\n続き")

      assert_equal "題 の 続き", history.first[2]
    end

    it "無いファイルは足さずに 1 で終わる" do
      result = reads("add", "nothing.md", "題")

      assert_equal 1, result.exit_code
      assert_match(/no such file/, result.stderr)
    end

    it "題が無ければ使い方の1行を出して 1 で終わる" do
      plan_a
      result = reads("add", "plan-a.md")

      assert_equal 1, result.exit_code
      assert_match(/\Areads: usage:/, result.stderr)
    end
  end

  it "reads.css を読む HTML は、/tmp の外でも写して共通の CSS を置く" do
    skip "一時フォルダが /tmp の下" if sandbox.root.start_with?(File.realpath("/tmp") + "/")
    sandbox.write("work/page.html", %(<link href="reads.css">))
    reads("add", "page.html", "ページ")

    path, source = history.first.values_at(3, 4)
    assert_equal sandbox.path("work/page.html"), source
    assert File.file?(File.join(File.dirname(path), "reads.css"))
  end

  describe "引数なし" do
    before do
      plan_a && plan_b
      reads("add", "--from", "wren", "plan-a.md", "案A")
      reads("add", "--from", "moss", "plan-b.md", "案B")
    end

    it "fzf に新しい順で、日時・名前・題・ファイル名を並べ、パスはタブの後ろに隠す" do
      reads

      assert_equal 2, menu.size
      assert_match(%r{\A\d\d/\d\d \d\d:\d\d  moss  案B  plan-b\.md\t#{plan_b}\z}, menu[0])
      assert_match(/  wren  案A  plan-a\.md\t/, menu[1])
      options = sandbox.calls("fzf").first
      assert_includes options, "--with-nth=1"
      assert_includes options, "--preview=head -n 60 {2}"
    end

    it "消えたファイルには（消えた）を付け、選んでも開かずに 1 で終わる" do
      File.delete(plan_a)

      result = reads(fzf_picks: "案A")

      assert_includes menu[1], "plan-a.md（消えた）"
      assert_equal 1, result.exit_code
      assert_empty sandbox.calls("nvim")
    end

    it "herdr-app の中では、画面の無い nvim で preview.lua のプレビューを出させて終える" do
      reads(fzf_picks: "案B", in_a_herdr_pane: true)

      assert_equal [["--headless", "-R", "-c", "lua require('features.preview').toggle()", "-c", "qa!", plan_b]], sandbox.calls("nvim")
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

      kinds.each { pick_the_file("x.#{it}", "x", in_a_herdr_pane: true) }

      assert_equal kinds.size, sandbox.calls("nvim").count { it.first == "--headless" }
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
