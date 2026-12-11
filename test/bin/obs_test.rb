require "minitest/autorun"
require_relative "../support/bin_tool_sandbox"

describe "obs" do
  let(:sandbox) { BinToolSandbox.new }
  after { sandbox.cleanup }

  it "今のフォルダからの相対パスを絶対パスにし、URL エンコードして obsidian://open?path= で開く" do
    result = sandbox.run_tool("obs", "メモ 1.md")
    assert_equal 0, result.exit_code, result.output
    url = "obsidian://open?path=#{sandbox.work_dir}/%E3%83%A1%E3%83%A2%201.md"
    assert_equal [[url]], sandbox.calls("open")
  end

  it "絶対パスは、場所はそのままで、名前だけ URL エンコードする" do
    sandbox.run_tool("obs", "/tmp/a&b.md")
    assert_equal [["obsidian://open?path=/tmp/a%26b.md"]], sandbox.calls("open")
  end

  it "ファイルを渡さなければ、使い方の1行を出して 1 で終わる" do
    result = sandbox.run_tool("obs")
    assert_equal 1, result.exit_code
    assert_match(/\Aobs: usage: obs <file>/, result.stderr)
    assert_empty sandbox.calls("open")
  end

  it "--help は使い方を stdout に出して 0 で終わる" do
    result = sandbox.run_tool("obs", "--help")
    assert_equal 0, result.exit_code
    assert_match(/\Aobs - .*\nusage: obs <file>/, result.stdout)
  end
end
