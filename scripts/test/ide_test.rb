require "minitest/autorun"
require_relative "support/bin_tool_world"

describe "ide" do
  before do
    @world = BinToolWorld.new
    @world.fake_herdr_app
    @world.fake_fzf
  end

  after { @world.cleanup }

  it "default は、打ったペイン（P0）を下に分け、そのあと右に分ける" do
    result = @world.run("ide", "default", in_a_herdr_pane: true)
    assert_equal 0, result.exit_code, result.output
    assert_equal [%w[P0 down], %w[P0 right]], @world.herdr_splits
  end

  it "前に分けてできたペインを、次に分ける（grid は P0 → できた P1 → できた P2 の順に分ける）" do
    @world.run("ide", "grid", in_a_herdr_pane: true)
    assert_equal [%w[P0 down], %w[P1 right], %w[P2 right]], @world.herdr_splits
  end

  it "新しいペインのシェルは、ide を打ったフォルダで始まる" do
    @world.run("ide", "default", in_a_herdr_pane: true)
    assert_equal [@world.work_dir, @world.work_dir], @world.herdr_split_start_folders
  end

  it "引数が無ければ、レイアウトを fzf で選ばせて分ける" do
    result = @world.run("ide", fzf_picks: "grid", in_a_herdr_pane: true)
    assert_equal 0, result.exit_code, result.output
    assert_equal "default\ndefault-quad\ngrid\ngrid-full\n", @world.fzf_input
    assert_equal 3, @world.herdr_splits.size
  end

  it "fzf を閉じたら、分けずに 1 で終わる" do
    assert_equal 1, @world.run("ide", in_a_herdr_pane: true).exit_code
    assert_empty @world.herdr_splits
  end

  it "--preview <レイアウト> は、そのレイアウトの絵を出す（fzf のプレビューの入口）" do
    result = @world.run("ide", "--preview", "default")
    assert_equal 0, result.exit_code
    assert_equal "┌──────────────┬──────────────┐\n", result.stdout.lines.first
    assert_equal "└─────────────────────────────┘\n", result.stdout.lines.last
  end

  it "知らないレイアウトは、使えるレイアウトを並べて 1 で終わる" do
    result = @world.run("ide", "nope")
    assert_equal 1, result.exit_code
    assert_equal "ide: unknown layout: nope (layouts: default default-quad grid grid-full)\n", result.stderr
  end

  it "herdr-app のペインの外（HC_TERMINAL_ID が無い）では、分けずに 1 で終わる" do
    result = @world.run("ide", "default")
    assert_equal 1, result.exit_code
    assert_equal "ide: run it inside a herdr-app pane ($HC_TERMINAL_ID is not set)\n", result.stderr
  end
end
