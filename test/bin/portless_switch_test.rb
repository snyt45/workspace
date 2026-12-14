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
      assert_includes result.stdout, "usage: portless-switch [<name>", option
    end
  end

  it "引数が違えば、使い方を stderr に出して exit 1" do
    [["api", "a", "b"], ["--verbose"], ["api", "--verbose"], ["api", "https://example.com"], ["api", "http://localhost:3000/path"]].each do |args|
      result = sandbox.switch(*args)

      assert_equal 1, result.exit_code, args.inspect
      assert_includes result.stderr, "portless-switch: usage: portless-switch [<name>", args.inspect
      assert_empty sandbox.aliases, args.inspect
    end
  end
end

describe "portless-switch <name> <worktree か URL>" do
  let(:sandbox) { PortlessSwitchSandbox.new }
  after { sandbox.cleanup }

  it "worktree の名前なら、fzf を出さずにそのホスト名へ向ける" do
    sandbox.running(sandbox.route("a.api.localhost"), sandbox.route("b.api.localhost"))

    result = sandbox.switch("api", "b")

    assert_equal "http://api.localhost -> http://b.api.localhost\n", result.stdout
    assert_equal [%w[alias api 80 --upstream http://b.api.localhost]], sandbox.aliases
  end

  it "動いていない worktree の名前ならそう言い、何も変えない" do
    sandbox.running(sandbox.route("a.api.localhost"))

    result = sandbox.switch("api", "gone")

    assert_equal 1, result.exit_code
    assert_includes result.stderr, "gone is not a running worktree of http://api.localhost"
    assert_empty sandbox.aliases
  end

  it "localhost の URL は、何も動いていなくてもそのポートへ向ける" do
    result = sandbox.switch("api.toypo", "http://localhost:3000")

    assert_equal "http://api.toypo.localhost -> http://localhost:3000\n", result.stdout
    assert_equal [%w[alias api.toypo 3000]], sandbox.aliases
  end

  it "ほかのホストの URL は upstream にする" do
    sandbox.switch("api", "http://dev.local:8080/")

    assert_equal [%w[alias api 80 --upstream http://dev.local:8080]], sandbox.aliases
  end
end

describe "portless-switch <name> --stopped <worktree>" do
  let(:sandbox) { PortlessSwitchSandbox.new }
  after { sandbox.cleanup }

  def app(worktree, started:) = sandbox.route("#{worktree}.api.localhost").merge("registeredAt" => started)

  it "向いていた worktree を止めたら、残りで一番新しく起動したものへ向ける" do
    sandbox.running(sandbox.api_pointing_at("b.api.localhost"), app("main", started: 1), app("a", started: 3),
                    app("c", started: 2), app("b", started: 4))

    result = sandbox.switch("api", "--stopped", "b")

    assert_equal "http://api.localhost -> http://a.api.localhost\n", result.stdout
    assert_equal [%w[alias api 80 --upstream http://a.api.localhost]], sandbox.aliases
  end

  it "ほかに動いていなければ、向き先を消す" do
    sandbox.running(sandbox.api_pointing_at("b.api.localhost"), app("b", started: 1))

    result = sandbox.switch("api", "--stopped", "b")

    assert_equal "http://api.localhost -> (not set)\n", result.stdout
    assert_equal [%w[alias --remove api]], sandbox.aliases
  end

  it "ほかを向いているか、どこも向いていなければ何も変えない" do
    sandbox.running(sandbox.api_pointing_at("a.api.localhost"), app("a", started: 1), app("b", started: 2))
    assert_equal 0, sandbox.switch("api", "--stopped", "b").exit_code
    sandbox.running(app("a", started: 1))
    assert_equal 0, sandbox.switch("api", "--stopped", "a").exit_code

    assert_empty sandbox.aliases
  end
end

describe "portless-switch（引数なし）" do
  let(:sandbox) { PortlessSwitchSandbox.new }
  after { sandbox.cleanup }

  it "向けた名前と worktree が動いている名前を、今の向き先と並べる" do
    sandbox.running(sandbox.alias_to_port("web.toypo.localhost", 3001), sandbox.api_pointing_at("a.api.localhost"),
                    sandbox.route("a.api.localhost"), sandbox.route("a.lma.toypo.localhost"), sandbox.route("myapp.localhost"))

    assert_equal <<~TEXT, sandbox.switch.stdout
      http://api.localhost       -> http://a.api.localhost
      http://lma.toypo.localhost -> (not set)
      http://web.toypo.localhost -> http://localhost:3001
    TEXT
  end

  it "何も無ければそう言う" do
    result = sandbox.switch

    assert_equal 0, result.exit_code
    assert_equal "no names yet: none points anywhere and no worktree is running\n", result.stdout
  end
end
