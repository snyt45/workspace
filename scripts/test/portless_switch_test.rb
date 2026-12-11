require "minitest/autorun"
require_relative "support/portless_switch_sandbox"

describe "portless-switch <name>" do
  before { @s = PortlessSwitchSandbox.new }
  after { @s.remove }

  it "その名前の worktree だけを並べる" do
    @s.running(@s.route("b.api.localhost"), @s.route("a.api.localhost"), @s.route("a.web.localhost"), @s.route("api.localhost"))

    _(@s.menu_shown_for("api")).must_equal ["  a   http://a.api.localhost", "  b   http://b.api.localhost"]
  end

  it "選んだ worktree へ、プロキシを通してホスト名で向ける" do
    @s.running(@s.route("a.api.localhost"))
    @s.fzf_picks("a")

    result = @s.switch("api")

    _(result.stdout).must_equal "http://api.localhost -> http://a.api.localhost\n"
    _(@s.aliases).must_equal [%w[alias api 80 --upstream http://a.api.localhost]]
  end

  it "点を含む名前でも動く" do
    @s.running(@s.route("a.api.toypo.localhost"), @s.route("a.web.toypo.localhost"))
    @s.fzf_picks("a")

    @s.switch("api.toypo")

    _(@s.aliases).must_equal [%w[alias api.toypo 80 --upstream http://a.api.toypo.localhost]]
  end

  it "名前を見出しとプロンプトに出し、どこへ向けるかを聞く" do
    @s.running(@s.route("a.api.localhost"))

    _(@s.header_shown_for("api")).must_equal ["Point http://api.localhost at:"]
    _(@s.prompt_shown_for("api")).must_equal "api> "
  end

  it "名前がまだどこにも向いていなければ、印を付けない" do
    @s.running(@s.route("a.api.localhost"))

    _(@s.menu_shown_for("api")).must_equal ["  a   http://a.api.localhost"]
  end

  it "今の向き先を先頭に置き、● だけで示す" do
    @s.running(@s.api_pointing_at("b.api.localhost"), @s.route("a.api.localhost"), @s.route("b.api.localhost"))

    _(@s.menu_shown_for("api")).must_equal ["● b   http://b.api.localhost", "  a   http://a.api.localhost"]
  end

  it "今の向き先が並びに無ければ、見出しでそれを言う" do
    @s.running(@s.api_pointing_at("gone.api.localhost"), @s.route("a.api.localhost"))

    _(@s.header_shown_for("api")).must_equal [
      "Point http://api.localhost at:", "(now: http://gone.api.localhost, which is not listed)"
    ]
  end

  it "動いている worktree が無ければそう言い、何も変えない" do
    result = @s.switch("api")

    _(result.status).must_equal 1
    _(result.stderr).must_include "no running worktree of http://api.localhost"
    _(@s.aliases).must_be_empty
  end

  it "fzf を閉じれば、fzf と同じ終了コードで終わり、何も変えない" do
    @s.running(@s.route("a.api.localhost"))
    @s.fzf_is_closed

    result = @s.switch("api")

    _(result.status).must_equal 130
    _(@s.aliases).must_be_empty
  end

  it "引数が違えば、使い方を出して失敗する" do
    [[], ["api", "3000"], ["--help"]].each do |args|
      result = @s.switch(*args)

      _(result.status).must_equal 2, args.inspect
      _(result.stderr).must_include "usage: portless-switch <name>", args.inspect
    end
  end
end
