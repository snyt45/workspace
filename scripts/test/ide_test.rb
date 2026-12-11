require "minitest/autorun"
require_relative "support/bin_tool_world"

describe "ide" do
  before do
    @world = BinToolWorld.new
    @world.fake_herdr_app
    @world.fake_fzf
  end

  after { @world.cleanup }

  it "default は、打ったペインを下に分け、そのあと右に分ける" do
    result = @world.run("ide", "default", env: BinToolWorld::IN_A_PANE)
    assert_equal 0, result.exit_code, result.output
    assert_equal [%w[P0 down], %w[P0 right]], @world.herdr_splits
  end

  it "表の分け方の「分ける元」は、前に分けてできたペインを名前で指す" do
    @world.run("ide", "grid-full", env: BinToolWorld::IN_A_PANE)
    assert_equal [%w[P0 down], %w[P1 right], %w[P2 right], %w[P0 down], %w[P4 right], %w[P5 right]], @world.herdr_splits
  end

  it "新しいペインのシェルは、ide を打ったフォルダで始まる" do
    @world.run("ide", "default", env: BinToolWorld::IN_A_PANE)
    assert_equal ["sh", "-c", 'cd "$1" && exec "${SHELL:-zsh}" -l', "sh", @world.work_dir], @world.herdr_split_shell_argv
  end

  it "引数が無ければ、レイアウトを fzf で選ばせて分ける" do
    result = @world.run("ide", env: BinToolWorld::IN_A_PANE.merge("FZF_PICKS" => "grid"))
    assert_equal 0, result.exit_code, result.output
    assert_equal "default\ndefault-quad\ngrid\ngrid-full\n", @world.fzf_input
    assert_equal [%w[P0 down], %w[P1 right], %w[P2 right]], @world.herdr_splits
  end

  it "fzf を閉じたら、分けずに 1 で終わる" do
    assert_equal 1, @world.run("ide", env: BinToolWorld::IN_A_PANE).exit_code
    assert_empty @world.herdr_splits
  end

  it "--preview <レイアウト> は、そのレイアウトの絵を出す（fzf のプレビューの入口）" do
    result = @world.run("ide", "--preview", "default")
    assert_equal 0, result.exit_code
    assert_equal "┌──────────────┬──────────────┐\n", result.stdout.lines.first
    assert_equal "└─────────────────────────────┘\n", result.stdout.lines.last
  end

  it "知らないレイアウトは、使えるレイアウトを並べて 1 で終わる" do
    result = @world.run("ide", "nope", env: BinToolWorld::IN_A_PANE)
    assert_equal 1, result.exit_code
    assert_equal "ide: 知らないレイアウト: nope（使えるのは default default-quad grid grid-full）\n", result.stderr
  end

  it "herdr-app のペインの外（HC_TERMINAL_ID が無い）では、1 で終わる" do
    result = @world.run("ide", "default", env: { "HC_TERMINAL_ID" => nil })
    assert_equal 1, result.exit_code
    assert_equal "ide: herdr-app のペインの中で実行してください\n", result.stderr
  end
end
