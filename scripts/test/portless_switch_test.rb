require "minitest/autorun"
require_relative "support/portless_switch_sandbox"

describe "portless-switch <name>" do
  before { @s = PortlessSwitchSandbox.new }
  after { @s.remove }

  it "その名前の worktree だけを並べる" do
    @s.running(@s.route("b.api.localhost"), @s.route("a.api.localhost"), @s.route("a.web.localhost"), @s.route("api.localhost"))

    assert_equal ["  a   http://a.api.localhost", "  b   http://b.api.localhost"], @s.menu_shown_for("api")
  end

  it "選んだ worktree へ、プロキシを通してホスト名で向ける" do
    @s.running(@s.route("a.api.localhost"))
    @s.fzf_picks("a")

    result = @s.switch("api")

    assert_equal "http://api.localhost -> http://a.api.localhost\n", result.stdout
    assert_equal [%w[alias api 80 --upstream http://a.api.localhost]], @s.aliases
  end

  it "点を含む名前でも動く" do
    @s.running(@s.route("a.api.toypo.localhost"), @s.route("a.web.toypo.localhost"))
    @s.fzf_picks("a")

    @s.switch("api.toypo")

    assert_equal [%w[alias api.toypo 80 --upstream http://a.api.toypo.localhost]], @s.aliases
  end

  it "名前を見出しとプロンプトに出し、どこへ向けるかを聞く" do
    @s.running(@s.route("a.api.localhost"))

    assert_equal ["Point http://api.localhost at:"], @s.header_shown_for("api")
    assert_equal "api> ", @s.prompt_shown_for("api")
  end

  it "名前がまだどこにも向いていなければ、印を付けない" do
    @s.running(@s.route("a.api.localhost"))

    assert_equal ["  a   http://a.api.localhost"], @s.menu_shown_for("api")
  end

  it "今の向き先を先頭に置き、● だけで示す" do
    @s.running(@s.api_pointing_at("b.api.localhost"), @s.route("a.api.localhost"), @s.route("b.api.localhost"))

    assert_equal ["● b   http://b.api.localhost", "  a   http://a.api.localhost"], @s.menu_shown_for("api")
  end

  it "今の向き先が並びに無ければ、見出しでそれを言う" do
    @s.running(@s.api_pointing_at("gone.api.localhost"), @s.route("a.api.localhost"))

    expected = ["Point http://api.localhost at:", "(now: http://gone.api.localhost, which is not listed)"]
    assert_equal expected, @s.header_shown_for("api")
  end

  it "動いている worktree が無ければそう言い、何も変えない" do
    result = @s.switch("api")

    assert_equal 1, result.status
    assert_includes result.stderr, "no running worktree of http://api.localhost"
    assert_empty @s.aliases
  end

  it "fzf を閉じれば、fzf と同じ終了コードで終わり、何も変えない" do
    @s.running(@s.route("a.api.localhost"))
    @s.fzf_is_closed

    result = @s.switch("api")

    assert_equal 130, result.status
    assert_empty @s.aliases
  end

  it "引数が違えば、使い方を出して失敗する" do
    [[], ["api", "3000"], ["--help"]].each do |args|
      result = @s.switch(*args)

      assert_equal 2, result.status, args.inspect
      assert_includes result.stderr, "usage: portless-switch <name>", args.inspect
    end
  end
end
