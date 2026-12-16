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

    it "--keep は写しを取り、写しのパスを残す（元が消えても読める）" do
      plan_a
      reads("add", "--keep", "plan-a.md", "案A")
      File.delete(plan_a)

      copy = history.first[3]
      assert_match(%r{\A#{state}/reads/\d{8}-\d{6}-plan-a\.md\z}, copy)
      assert_equal "# 案A\n", File.read(copy)
    end

    it "200行を超えたら古い行を落とし、落ちた行の写しも消す" do
      plan_a && plan_b
      reads("add", "--keep", "plan-a.md", "最初")
      first_copy = history.first[3]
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
