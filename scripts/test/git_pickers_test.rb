require "minitest/autorun"
require_relative "support/bin_tool_world"

describe "git-bc" do
  before do
    @world = BinToolWorld.new
    @world.fake_fzf
    @world.clone_of_a_repository_with_branch("only-on-origin")
    @world.git("branch", "local-one")
  end

  after { @world.cleanup }

  it "ブランチを新しいコミット順に fzf へ並べ、HEAD の行は出さない" do
    @world.run("git-bc", env: { "FZF_PICKS" => "local-one" })
    refute_includes @world.fzf_input, "HEAD"
    assert_includes @world.fzf_input, "remotes/origin/only-on-origin"
  end

  it "選んだローカルのブランチへ移る" do
    result = @world.run("git-bc", env: { "FZF_PICKS" => "local-one" })
    assert_equal 0, result.exit_code, result.output
    assert_equal "local-one", @world.git("branch", "--show-current")
  end

  it "remote のブランチを選ぶと、remote の名前を外した名前で移る" do
    result = @world.run("git-bc", env: { "FZF_PICKS" => "remotes/origin/only-on-origin" })
    assert_equal 0, result.exit_code, result.output
    assert_equal "only-on-origin", @world.git("branch", "--show-current")
  end

  it "fzf を閉じたら何もせず 1 で終わる" do
    assert_equal 1, @world.run("git-bc").exit_code
    assert_equal "main", @world.git("branch", "--show-current")
  end
end

describe "git-fixup" do
  before do
    @world = BinToolWorld.new
    @world.fake_fzf
    @world.git("init", "-q", "-b", "main")
    %w[first second third].each { |subject| @world.commit(subject) }
  end

  after { @world.cleanup }

  it "直近のコミットを「短い hash 件名」で fzf へ並べる" do
    @world.run("git-fixup", env: { "FZF_PICKS" => "second" })
    assert_equal %w[third second first], @world.fzf_input.lines.map { |line| line.split.last }
    assert_match(/\A\h{7} third\n/, @world.fzf_input)
  end

  it "選んだコミットへの fixup コミットを作る" do
    @world.stage_a_change
    result = @world.run("git-fixup", env: { "FZF_PICKS" => "second" })
    assert_equal 0, result.exit_code, result.output
    assert_equal "fixup! second", @world.git("log", "-1", "--format=%s")
  end

  it "fzf を閉じたら何もせず 1 で終わる" do
    assert_equal 1, @world.run("git-fixup").exit_code
    assert_equal "third", @world.git("log", "-1", "--format=%s")
  end
end
