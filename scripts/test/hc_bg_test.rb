require "minitest/autorun"
require_relative "support/hc_bg_sandbox"

describe "hc-bg" do
  before { @s = HcBgSandbox.new }
  after { @s.remove }

  describe "start <role> <command>..." do
    it "プロジェクトのフォルダ名と役から端末の名前を作り、札を付けて裏で起動し、名前を返す" do
      result = @s.hc_bg("start", "web", "yarn", "start")

      _(result.stdout).must_equal "feat-foo-bar-web\n"
      _(@s.hc_calls).must_equal [@s.run_call("feat-foo-bar-web", @s.project, "yarn", "start")]
    end

    it "下のフォルダで打つと、名前と札はプロジェクトのまま、そのフォルダで動かす" do
      subfolder = @s.folder("Feat-Foo_bar", "apps", "web")

      result = @s.hc_bg("start", "web", "vite", cwd: subfolder)

      _(result.stdout).must_equal "feat-foo-bar-web\n"
      _(@s.hc_calls).must_equal [@s.run_call("feat-foo-bar-web", subfolder, "vite")]
    end

    it "git の外では、いまのフォルダがプロジェクトになる" do
      plain = @s.folder("plain")

      result = @s.hc_bg("start", "web", "x", cwd: plain)

      _(result.stdout).must_equal "plain-web\n"
      _(@s.hc_calls).must_equal [@s.run_call("plain-web", plain, "x", label: "hc-bg=#{plain}")]
    end

    it "長いフォルダ名は、端末の名前が32文字に収まるように切る" do
      long = @s.folder("feat-code-scan-diagnostics-again")

      result = @s.hc_bg("start", "sidekiq", "x", cwd: long)

      _(result.stdout).must_equal "feat-code-scan-diagnosti-sidekiq\n"
    end

    it "端末を開けないと失敗する" do
      @s.hc_fails

      _(@s.hc_bg("start", "web", "yarn").status).must_equal 1
    end
  end

  describe "wait <name> <url>" do
    it "URL が成功の状態で答えれば、そのまま終わる" do
      result = @s.hc_bg("wait", "feat-foo-bar-web", @s.answering_url)

      _(result.status).must_equal 0
    end

    it "URL が HC_BG_WAIT_SECONDS 秒のうちに答えなければ、端末の最後の出力を見せて失敗する" do
      @s.hc_prints_on_read("Failed to start proxy.\n")

      result = @s.hc_bg("wait", "feat-foo-bar-web", HcBgSandbox::NOBODY_ANSWERS, env: { "HC_BG_WAIT_SECONDS" => "1" })

      _(result.status).must_equal 1
      _(result.stderr).must_include "no answer at #{HcBgSandbox::NOBODY_ANSWERS}"
      _(result.stderr).must_include "Failed to start proxy."
      _(@s.hc_calls).must_equal [%w[read --lines 20 feat-foo-bar-web]]
    end
  end

  describe "restart <name>" do
    it "動いている端末を止め、同じコマンド・場所・名前で起動し直す" do
      argv = ["env", "HOSTS=.a,.b", "sh", "-c", "echo 'it works' $PORT"]
      @s.hc_knows(@s.terminal("t2", name: "feat-foo-bar-web", argv: argv))

      result = @s.hc_bg("restart", "feat-foo-bar-web")

      _(result.stdout).must_equal "feat-foo-bar-web\n"
      _(@s.hc_calls.last(2)).must_equal [%w[kill t2], @s.run_call("feat-foo-bar-web", @s.project, *argv)]
    end

    it "終わった端末は止めずに、アドレスの順でなく作った時刻がいちばん新しい物を起動し直す" do
      older_but_last_by_address = @s.terminal("tz", name: "feat-foo-bar-web", state: "finished", created_ms: 1, argv: ["old"])
      newer = @s.terminal("t10", name: "feat-foo-bar-web", state: "finished", created_ms: 2, argv: ["new"])
      @s.hc_knows(older_but_last_by_address, newer)

      @s.hc_bg("restart", "feat-foo-bar-web")

      _(@s.hc_calls.map(&:first)).wont_include "kill"
      _(@s.hc_calls.last).must_equal @s.run_call("feat-foo-bar-web", @s.project, "new")
    end

    it "どのフォルダで打っても、名前で見つける" do
      @s.hc_knows(@s.terminal("t2", name: "feat-foo-bar-web"))

      result = @s.hc_bg("restart", "feat-foo-bar-web", cwd: @s.folder("elsewhere"))

      _(result.status).must_equal 0
      _(@s.hc_calls.last).must_equal @s.run_call("feat-foo-bar-web", @s.project, "yarn")
    end

    it "引き継ぐ札は hc-bg の札だけ" do
      @s.hc_knows(@s.terminal("t2", name: "feat-foo-bar-web", labels: { "hc-bg" => @s.project, "wt" => "old" }))

      @s.hc_bg("restart", "feat-foo-bar-web")

      _(@s.hc_calls.last).must_equal @s.run_call("feat-foo-bar-web", @s.project, "yarn")
    end

    it "hc-bg が起動していない端末は起動し直さない" do
      @s.hc_knows(@s.terminal("t2", name: "feat-foo-bar-web", labels: { "wt" => "old" }))

      result = @s.hc_bg("restart", "feat-foo-bar-web")

      _(result.status).must_equal 1
      _(result.stderr).must_include "nothing to restart"
      _(@s.hc_calls.map(&:first)).wont_include "run"
    end
  end

  describe "stop" do
    it "このプロジェクトで start した端末を止め、終わった物も含めて hc の記録から消す" do
      @s.hc_lists(live: ["t1"], all: ["t1", "t0"])

      result = @s.hc_bg("stop", cwd: @s.folder("Feat-Foo_bar", "apps"))

      _(result.status).must_equal 0
      _(@s.hc_calls).must_equal [
        ["ls", "--json", "--label", "hc-bg=#{@s.project}"], %w[kill t1],
        ["ls", "--all", "--json", "--label", "hc-bg=#{@s.project}"], %w[rm t1], %w[rm t0]
      ]
    end
  end

  it "引数が違えば、使い方を出して失敗する" do
    [[], ["start"], ["start", "web"], ["wait", "name"], ["restart"], ["nonsense"]].each do |args|
      result = @s.hc_bg(*args)

      _(result.status).must_equal 1, args.inspect
      _(result.stderr).must_include "hc-bg", args.inspect
    end
  end
end
