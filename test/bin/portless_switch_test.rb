require "minitest/autorun"
require_relative "../support/portless_switch_sandbox"

describe "portless-switch <name>" do
  let(:sandbox) { PortlessSwitchSandbox.new }
  after { sandbox.cleanup }

  it "その名前の worktree だけを並べる" do
    sandbox.running(sandbox.route("b.api.localhost"), sandbox.route("a.api.localhost"), sandbox.route("a.web.localhost"), sandbox.route("api.localhost"))

    assert_equal ["  a   http://a.api.localhost", "  b   http://b.api.localhost"], sandbox.menu_shown_for("api")
  end

  it "選んだ worktree へ、プロキシを通してホスト名で向ける" do
    sandbox.running(sandbox.route("a.api.localhost"))
    sandbox.fzf_picks("a")

    result = sandbox.switch("api")

    assert_equal "http://api.localhost -> http://a.api.localhost\n", result.stdout
    assert_equal [%w[alias api 80 --upstream http://a.api.localhost]], sandbox.aliases
  end

  it "点を含む名前でも動く" do
    sandbox.running(sandbox.route("a.api.toypo.localhost"), sandbox.route("a.web.toypo.localhost"))
    sandbox.fzf_picks("a")

    sandbox.switch("api.toypo")

    assert_equal [%w[alias api.toypo 80 --upstream http://a.api.toypo.localhost]], sandbox.aliases
  end

  it "名前を見出しとプロンプトに出し、どこへ向けるかを聞く" do
    sandbox.running(sandbox.route("a.api.localhost"))

    assert_equal ["Point http://api.localhost at:"], sandbox.header_shown_for("api")
    assert_equal "api> ", sandbox.prompt_shown_for("api")
  end

  it "名前がまだどこにも向いていなければ、印を付けない" do
    sandbox.running(sandbox.route("a.api.localhost"))

    assert_equal ["  a   http://a.api.localhost"], sandbox.menu_shown_for("api")
  end

  it "今の向き先を先頭に置き、● だけで示す" do
    sandbox.running(sandbox.api_pointing_at("b.api.localhost"), sandbox.route("a.api.localhost"), sandbox.route("b.api.localhost"))

    assert_equal ["● b   http://b.api.localhost", "  a   http://a.api.localhost"], sandbox.menu_shown_for("api")
  end

  it "今の向き先が並びに無ければ、見出しでそれを言う" do
    sandbox.running(sandbox.api_pointing_at("gone.api.localhost"), sandbox.route("a.api.localhost"))

    expected = ["Point http://api.localhost at:", "(now: http://gone.api.localhost, which is not listed)"]
    assert_equal expected, sandbox.header_shown_for("api")
  end

  it "動いている worktree が無ければそう言い、何も変えない" do
    result = sandbox.switch("api")

    assert_equal 1, result.exit_code
    assert_includes result.stderr, "no running worktree of http://api.localhost"
    assert_empty sandbox.aliases
  end

  it "fzf を閉じれば、何も出さず exit 1 で終わり、何も変えない" do
    sandbox.running(sandbox.route("a.api.localhost"))
    sandbox.fzf_is_closed

    result = sandbox.switch("api")

    assert_equal 1, result.exit_code
    assert_equal "", result.stderr
    assert_empty sandbox.aliases
  end

  it "portless が失敗したら、そう言って exit 1" do
    sandbox.portless_fails

    result = sandbox.switch("api")

    assert_equal 1, result.exit_code
    assert_includes result.stderr, "portless-switch: portless list failed"
  end

  it "-h と --help は、使い方を stdout に出して exit 0" do
    ["-h", "--help"].each do |option|
      result = sandbox.switch(option)

      assert_equal 0, result.exit_code, option
      assert_includes result.stdout, "usage: portless-switch <name>", option
    end
  end

  it "引数が違えば、使い方を stderr に出して exit 1" do
    [[], ["api", "3000"], ["--verbose"]].each do |args|
      result = sandbox.switch(*args)

      assert_equal 1, result.exit_code, args.inspect
      assert_includes result.stderr, "portless-switch: usage: portless-switch <name>", args.inspect
    end
  end
end
