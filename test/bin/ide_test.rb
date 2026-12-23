require "minitest/autorun"
require_relative "../support/bin_tool_sandbox"

describe "ide" do
  let(:sandbox) { BinToolSandbox.new }

  before do
    sandbox.fake_herdr_app
    sandbox.fake_fzf
  end

  after { sandbox.cleanup }

  it "default は、打ったペイン（P0）を下に分け、そのあと右に分ける" do
    result = sandbox.run_tool("ide", "default", in_a_herdr_pane: true)
    assert_equal 0, result.exit_code, result.output
    assert_equal [%w[P0 down], %w[P0 right]], sandbox.herdr_splits
  end

  it "前に分けてできたペインを、次に分ける（grid は P0 → できた P1 → できた P2 の順に分ける）" do
    sandbox.run_tool("ide", "grid", in_a_herdr_pane: true)
    assert_equal [%w[P0 down], %w[P1 right], %w[P2 right]], sandbox.herdr_splits
  end

  it "新しいペインのシェルは、ide を打ったフォルダで始まる" do
    sandbox.run_tool("ide", "default", in_a_herdr_pane: true)
    assert_equal [sandbox.work_dir, sandbox.work_dir], sandbox.herdr_split_start_folders
  end

  it "引数が無ければ、レイアウトを fzf で選ばせて分ける" do
    result = sandbox.run_tool("ide", fzf_picks: "grid", in_a_herdr_pane: true)
    assert_equal 0, result.exit_code, result.output
    assert_equal "default\ndefault-quad\ngrid\ngrid-full\n", sandbox.fzf_input
    assert_equal 3, sandbox.herdr_splits.size
  end

  it "fzf を閉じたら、分けずに 1 で終わる" do
    assert_equal 1, sandbox.run_tool("ide", in_a_herdr_pane: true).exit_code
    assert_empty sandbox.herdr_splits
  end

  it "--preview <レイアウト> は、そのレイアウトの絵を出す（fzf のプレビューの入口）" do
    result = sandbox.run_tool("ide", "--preview", "default")
    assert_equal 0, result.exit_code
    assert_equal "┌──────────────┬──────────────┐\n", result.stdout.lines.first
    assert_equal "└─────────────────────────────┘\n", result.stdout.lines.last
  end

  it "知らないレイアウトは、使えるレイアウトを並べて 1 で終わる" do
    result = sandbox.run_tool("ide", "nope")
    assert_equal 1, result.exit_code
    assert_equal "ide: unknown layout: nope (layouts: default default-quad grid grid-full)\n", result.stderr
  end

  it "herdr-app の一覧が null なら、直し方を出し、分けずに 1 で終わる" do
    sandbox.fake_command("herdr-app", replies: { "ls" => "null" })
    result = sandbox.run_tool("ide", "default", in_a_herdr_pane: true)
    assert_equal [1, "ide: herdr-app ls has no spaces. Restart herdr-app and try again\n"], [result.exit_code, result.stderr]
    assert_empty sandbox.herdr_splits
  end

  it "herdr-app のペインの外（HC_TERMINAL_ID が無い）では、分けずに 1 で終わる" do
    result = sandbox.run_tool("ide", "default")
    assert_equal 1, result.exit_code
    assert_equal "ide: run it inside a herdr-app pane ($HC_TERMINAL_ID is not set)\n", result.stderr
  end
end
