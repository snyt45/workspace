require "minitest/autorun"
require_relative "support/fake_commands"

PORTLESS_SWITCH = File.expand_path("../../bin/bin/portless-switch", __dir__)

describe "portless-switch <name>" do
  before do
    @fakes = FakeCommands.new
    @fakes.fake_closed_chooser("fzf")
    running
  end

  after { @fakes.remove }

  def running(*routes)
    @fakes.fake("portless", replies_by_leading_words: { "list" => { "routes" => routes }.to_json })
  end

  def route(hostname)
    { "hostname" => hostname, "port" => 4000, "url" => "http://#{hostname}" }
  end

  def pointing_at(hostname)
    { "hostname" => "api.localhost", "port" => 80, "url" => "http://api.localhost",
      "upstream" => { "tls" => false, "host" => hostname } }
  end

  def switch(*args)
    @fakes.run(PORTLESS_SWITCH, *args, cwd: @fakes.root)
  end

  def menu_shown_for(name)
    switch(name)
    @fakes.input("fzf").lines.map(&:chomp)
  end

  def header_shown_for(name)
    switch(name)
    fzf_options = @fakes.calls("fzf").first
    fzf_options.find { |option| option.start_with?("--header=") }.sub("--header=", "").lines.map(&:chomp)
  end

  def aliases
    @fakes.calls("portless").select { |args| args.first == "alias" }
  end

  it "その名前の worktree だけを並べる" do
    running(route("b.api.localhost"), route("a.api.localhost"), route("a.web.localhost"), route("api.localhost"))

    _(menu_shown_for("api")).must_equal ["  a   http://a.api.localhost", "  b   http://b.api.localhost"]
  end

  it "選んだ worktree へ、プロキシを通してホスト名で向ける" do
    running(route("a.api.localhost"))
    @fakes.fake_chooser("fzf", choose: "a")

    result = switch("api")

    _(result.stdout).must_equal "http://api.localhost -> http://a.api.localhost\n"
    _(aliases).must_equal [%w[alias api 80 --upstream http://a.api.localhost]]
  end

  it "点を含む名前でも動く" do
    running(route("a.api.toypo.localhost"), route("a.web.toypo.localhost"))
    @fakes.fake_chooser("fzf", choose: "a")

    switch("api.toypo")

    _(aliases).must_equal [%w[alias api.toypo 80 --upstream http://a.api.toypo.localhost]]
  end

  it "名前を見出しとプロンプトに出し、どこへ向けるかを聞く" do
    running(route("a.api.localhost"))

    _(header_shown_for("api")).must_equal ["Point http://api.localhost at:"]
    _(@fakes.calls("fzf").first).must_include "--prompt=api> "
  end

  it "名前がまだどこにも向いていなければ、印を付けない" do
    running(route("a.api.localhost"))

    _(menu_shown_for("api")).must_equal ["  a   http://a.api.localhost"]
  end

  it "今の向き先を先頭に置き、● だけで示す" do
    running(pointing_at("b.api.localhost"), route("a.api.localhost"), route("b.api.localhost"))

    _(menu_shown_for("api")).must_equal ["● b   http://b.api.localhost", "  a   http://a.api.localhost"]
  end

  it "今の向き先が並びに無ければ、見出しでそれを言う" do
    running(pointing_at("gone.api.localhost"), route("a.api.localhost"))

    _(header_shown_for("api")).must_equal ["Point http://api.localhost at:", "(now: http://gone.api.localhost, which is not listed)"]
  end

  it "動いている worktree が無ければそう言い、何も変えない" do
    result = switch("api")

    _(result.status).must_equal 1
    _(result.stderr).must_include "no running worktree of http://api.localhost"
    _(aliases).must_be_empty
  end

  it "fzf を閉じれば何も変えない" do
    running(route("a.api.localhost"))
    @fakes.fake_closed_chooser("fzf")

    result = switch("api")

    _(result.status).must_equal 130
    _(aliases).must_be_empty
  end

  it "引数が違えば、使い方を出して失敗する" do
    [[], ["api", "3000"], ["--help"]].each do |args|
      result = switch(*args)

      _(result.status).must_equal 2, args.inspect
      _(result.stderr).must_include "usage: portless-switch <name>", args.inspect
    end
  end
end
