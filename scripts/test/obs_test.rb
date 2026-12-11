require "minitest/autorun"
require_relative "support/bin_tool_world"

describe "obs" do
  before { @world = BinToolWorld.new }
  after { @world.cleanup }

  it "ファイルの絶対パスを、obsidian://open?path= の URL にして open に渡す" do
    result = @world.run("obs", "メモ 1.md")
    assert_equal 0, result.exit_code, result.output
    url = "obsidian://open?path=#{@world.work_dir}/%E3%83%A1%E3%83%A2%201.md"
    assert_equal [[url]], @world.calls("open")
  end

  it "絶対パスはそのまま使う" do
    @world.run("obs", "/tmp/a&b.md")
    assert_equal [["obsidian://open?path=/tmp/a%26b.md"]], @world.calls("open")
  end

  it "ファイルを渡さなければ、使い方を出して 1 で終わる" do
    result = @world.run("obs")
    assert_equal 1, result.exit_code
    assert_equal "usage: obs <file>\n", result.stderr
    assert_empty @world.calls("open")
  end
end
