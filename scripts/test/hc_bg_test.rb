require "minitest/autorun"
require "webrick"
require_relative "support/fake_commands"

HC_BG = File.expand_path("../../bin/bin/hc-bg", __dir__)
NOBODY_ANSWERS = "http://127.0.0.1:9/".freeze

describe "hc-bg" do
  before do
    @fakes = FakeCommands.new
    @project = @fakes.git_repository("Feat-Foo_bar")
    @fakes.fake("hc")
  end

  after { @fakes.remove }

  def hc_bg(*args, cwd: @project, env: {})
    @fakes.run(HC_BG, *args, cwd: cwd, env: env)
  end

  def run_call(name, cwd, label, *command)
    ["run", "--bg", "--json", "--no-parent", "--name", name, "--cwd", cwd, "--label", label, "--", *command]
  end

  def terminal(address, name:, state: "live", created_ms: 1, argv: ["yarn"], labels: { "hc-bg" => @project })
    { "address" => address, "name" => name, "state" => state, "created_ms" => created_ms,
      "argv" => argv, "cwd" => @project, "labels" => labels }
  end

  def fake_hc_knowing(*terminals)
    replies = { "ls" => { "terminals" => terminals }.to_json }
    terminals.each { |t| replies["get #{t['address']}"] = t.to_json }
    @fakes.fake("hc", replies_by_leading_words: replies)
  end

  def fake_hc_listing(live:, all:)
    @fakes.fake("hc", replies_by_leading_words: {
      "ls --json" => { "terminals" => live.map { |address| { "address" => address } } }.to_json,
      "ls --all --json" => { "terminals" => all.map { |address| { "address" => address } } }.to_json
    })
  end

  describe "start <role> <command>..." do
    it "プロジェクトのフォルダ名と役から端末の名前を作り、札を付けて裏で起動し、名前を返す" do
      result = hc_bg("start", "web", "yarn", "start")

      _(result.stdout).must_equal "feat-foo-bar-web\n"
      _(@fakes.calls("hc")).must_equal [run_call("feat-foo-bar-web", @project, "hc-bg=#{@project}", "yarn", "start")]
    end

    it "下のフォルダで打つと、名前と札はプロジェクトのまま、そのフォルダで動かす" do
      subfolder = @fakes.folder("Feat-Foo_bar", "apps", "web")

      result = hc_bg("start", "web", "vite", cwd: subfolder)

      _(result.stdout).must_equal "feat-foo-bar-web\n"
      _(@fakes.calls("hc")).must_equal [run_call("feat-foo-bar-web", subfolder, "hc-bg=#{@project}", "vite")]
    end

    it "git の外では、いまのフォルダがプロジェクトになる" do
      plain = @fakes.folder("plain")

      result = hc_bg("start", "web", "x", cwd: plain)

      _(result.stdout).must_equal "plain-web\n"
      _(@fakes.calls("hc").first).must_include "hc-bg=#{plain}"
    end

    it "長いフォルダ名は、端末の名前が32文字に収まるように切る" do
      long = @fakes.folder("feat-code-scan-diagnostics-again")

      result = hc_bg("start", "sidekiq", "x", cwd: long)

      _(result.stdout).must_equal "feat-code-scan-diagnosti-sidekiq\n"
    end

    it "端末を開けないと失敗する" do
      @fakes.fake("hc", status: 1)

      _(hc_bg("start", "web", "yarn").status).must_equal 1
    end
  end

  describe "wait <name> <url>" do
    before do
      @server = WEBrick::HTTPServer.new(Port: 0, Logger: WEBrick::Log.new(File::NULL), AccessLog: [])
      @server.mount_proc("/") { |_request, response| response.body = "ok" }
      Thread.new { @server.start }
    end

    after { @server.shutdown }

    it "URL が成功の状態で答えれば、そのまま終わる" do
      result = hc_bg("wait", "feat-foo-bar-web", "http://127.0.0.1:#{@server.config[:Port]}/")

      _(result.status).must_equal 0
    end

    it "URL が答えないままなら、端末の最後の出力を見せて失敗する" do
      @fakes.fake("hc", replies_by_leading_words: { "read" => "Failed to start proxy.\n" })

      result = hc_bg("wait", "feat-foo-bar-web", NOBODY_ANSWERS, env: { "HC_BG_WAIT_SECONDS" => "1" })

      _(result.status).must_equal 1
      _(result.stderr).must_include "no answer at #{NOBODY_ANSWERS}"
      _(result.stderr).must_include "Failed to start proxy."
      _(@fakes.calls("hc")).must_equal [%w[read --lines 20 feat-foo-bar-web]]
    end
  end

  describe "restart <name>" do
    it "動いている端末を止め、同じコマンド・場所・名前で起動し直す" do
      argv = ["env", "HOSTS=.a,.b", "sh", "-c", "echo 'it works' $PORT"]
      fake_hc_knowing(terminal("t2", name: "feat-foo-bar-web", argv: argv))

      result = hc_bg("restart", "feat-foo-bar-web")

      _(result.stdout).must_equal "feat-foo-bar-web\n"
      _(@fakes.calls("hc").last(2)).must_equal [
        %w[kill t2], run_call("feat-foo-bar-web", @project, "hc-bg=#{@project}", *argv)
      ]
    end

    it "終わった端末は止めずに、アドレスの順でなく作った時刻がいちばん新しい物を起動し直す" do
      older_but_last_by_address = terminal("tz", name: "feat-foo-bar-web", state: "finished", created_ms: 1, argv: ["old"])
      newer = terminal("t10", name: "feat-foo-bar-web", state: "finished", created_ms: 2, argv: ["new"])
      fake_hc_knowing(older_but_last_by_address, newer)

      hc_bg("restart", "feat-foo-bar-web")

      _(@fakes.calls("hc").map(&:first)).wont_include "kill"
      _(@fakes.calls("hc").last).must_equal run_call("feat-foo-bar-web", @project, "hc-bg=#{@project}", "new")
    end

    it "どのフォルダで打っても、名前で見つける" do
      fake_hc_knowing(terminal("t2", name: "feat-foo-bar-web"))

      result = hc_bg("restart", "feat-foo-bar-web", cwd: @fakes.folder("elsewhere"))

      _(result.status).must_equal 0
      _(@fakes.calls("hc").last).must_equal run_call("feat-foo-bar-web", @project, "hc-bg=#{@project}", "yarn")
    end

    it "引き継ぐ札は hc-bg の札だけ" do
      labels = { "hc-bg" => @project, "wt" => "old" }
      fake_hc_knowing(terminal("t2", name: "feat-foo-bar-web", labels: labels))

      hc_bg("restart", "feat-foo-bar-web")

      _(@fakes.calls("hc").last).must_equal run_call("feat-foo-bar-web", @project, "hc-bg=#{@project}", "yarn")
    end

    it "hc-bg が起動していない端末は起動し直さない" do
      fake_hc_knowing(terminal("t2", name: "feat-foo-bar-web", labels: { "wt" => "old" }))

      result = hc_bg("restart", "feat-foo-bar-web")

      _(result.status).must_equal 1
      _(result.stderr).must_include "nothing to restart"
      _(@fakes.calls("hc").map(&:first)).wont_include "run"
    end
  end

  describe "stop" do
    it "このプロジェクトで start した端末を止め、終わった物も含めて hc の記録から消す" do
      fake_hc_listing(live: ["t1"], all: ["t1", "t0"])

      result = hc_bg("stop", cwd: @fakes.folder("Feat-Foo_bar", "apps"))

      _(result.status).must_equal 0
      _(@fakes.calls("hc")).must_equal [
        ["ls", "--json", "--label", "hc-bg=#{@project}"], %w[kill t1],
        ["ls", "--all", "--json", "--label", "hc-bg=#{@project}"], %w[rm t1], %w[rm t0]
      ]
    end
  end

  it "引数が違えば、使い方を出して失敗する" do
    [[], ["start"], ["start", "web"], ["wait", "name"], ["restart"], ["nonsense"]].each do |args|
      result = hc_bg(*args)

      _(result.status).must_equal 1, args.inspect
      _(result.stderr).must_include "hc-bg", args.inspect
    end
  end
end
