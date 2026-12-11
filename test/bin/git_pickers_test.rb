require "minitest/autorun"
require_relative "../support/bin_tool_sandbox"

describe "git-bc" do
  let(:sandbox) { BinToolSandbox.new }

  before do
    sandbox.fake_fzf
    sandbox.clone_of_a_repository_with_branch("only-on-origin")
    sandbox.branch_with_a_new_commit("newest")
    sandbox.work_git("branch", "fix-HEADER")
  end

  after { sandbox.cleanup }

  it "ブランチを新しいコミット順に fzf へ並べ、HEAD の行は出さない" do
    sandbox.run_tool("git-bc", fzf_picks: "newest")
    assert_includes sandbox.fzf_input.lines.first, "newest"
    assert_includes sandbox.fzf_input, "fix-HEADER"
    refute_includes sandbox.fzf_input, "HEAD ->"
  end

  it "選んだローカルのブランチへ移る" do
    result = sandbox.run_tool("git-bc", fzf_picks: "fix-HEADER")
    assert_equal 0, result.exit_code, result.output
    assert_equal "fix-HEADER", sandbox.work_git("branch", "--show-current")
  end

  it "remote のブランチを選ぶと、remote の名前を外した名前で移る" do
    result = sandbox.run_tool("git-bc", fzf_picks: "remotes/origin/only-on-origin")
    assert_equal 0, result.exit_code, result.output
    assert_equal "only-on-origin", sandbox.work_git("branch", "--show-current")
  end

  it "fzf を閉じたら何もせず 1 で終わる" do
    assert_equal 1, sandbox.run_tool("git-bc").exit_code
    assert_equal "main", sandbox.work_git("branch", "--show-current")
  end
end

describe "git-fixup" do
  let(:sandbox) { BinToolSandbox.new }

  before do
    sandbox.fake_fzf
    sandbox.work_git("init", "-q", "-b", "main")
    %w[first second third].each { |subject| sandbox.commit(subject) }
  end

  after { sandbox.cleanup }

  it "直近のコミットを、新しい順に「短い hash 件名」で fzf へ並べる" do
    sandbox.run_tool("git-fixup", fzf_picks: "second")
    assert_equal %w[third second first], sandbox.fzf_input.lines.map { |line| line.split.last }
    assert_match(/\A\h{7} third\n/, sandbox.fzf_input)
  end

  it "選んだコミットへの fixup コミットを作る" do
    sandbox.stage_a_change
    result = sandbox.run_tool("git-fixup", fzf_picks: "second")
    assert_equal 0, result.exit_code, result.output
    assert_equal "fixup! second", sandbox.work_git("log", "-1", "--format=%s")
  end

  it "fzf を閉じたら何もせず 1 で終わる" do
    assert_equal 1, sandbox.run_tool("git-fixup").exit_code
    assert_equal "third", sandbox.work_git("log", "-1", "--format=%s")
  end
end

describe "git のリポジトリの外" do
  let(:sandbox) { BinToolSandbox.new }
  after { sandbox.cleanup }

  it "git-bc と git-fixup は、fzf を開かずに理由を言って 1 で終わる" do
    %w[git-bc git-fixup].each do |tool|
      result = sandbox.run_tool(tool)
      assert_equal 1, result.exit_code
      assert_equal "#{tool}: not inside a git repository\n", result.stderr
    end
  end
end

describe "git-bc と git-fixup の使い方" do
  let(:sandbox) { BinToolSandbox.new }
  after { sandbox.cleanup }

  it "--help は使い方を stdout に出して 0、知らない引数は「道具: usage:」で 1 で終わる" do
    %w[git-bc git-fixup].each do |tool|
      assert_match(/\A#{tool} - .*\nusage: git /, sandbox.run_tool(tool, "--help").stdout)
      wrong = sandbox.run_tool(tool, "extra")
      assert_equal 1, wrong.exit_code
      assert_match(/\A#{tool}: usage: git /, wrong.stderr)
    end
  end
end
