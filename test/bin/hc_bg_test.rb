require "minitest/autorun"
require_relative "../support/hc_bg_sandbox"

describe "hc-bg" do
  let(:sandbox) { HcBgSandbox.new }
  after { sandbox.cleanup }

  describe "start <name> <command>..." do
    it "渡された名前の端末を、プロジェクトの札を付けて裏で起動し、名前を返す" do
      result = sandbox.hc_bg("start", "feat-foo-bar-web", "yarn", "start")
  
      assert_equal "feat-foo-bar-web\n", result.stdout
      assert_equal [sandbox.run_call("feat-foo-bar-web", sandbox.project, "yarn", "start")], sandbox.hc_calls
    end
  
    it "下のフォルダで打つと、札はプロジェクトのまま、そのフォルダで動かす" do
      subfolder = sandbox.folder("Feat-Foo_bar", "apps", "web")
  
      sandbox.hc_bg("start", "feat-foo-bar-web", "vite", cwd: subfolder)
  
      assert_equal [sandbox.run_call("feat-foo-bar-web", subfolder, "vite")], sandbox.hc_calls
    end
  
    it "git の外では、いまのフォルダがプロジェクトになる" do
      plain = sandbox.folder("plain")
  
      sandbox.hc_bg("start", "plain-web", "x", cwd: plain)
  
      assert_equal [sandbox.run_call("plain-web", plain, "x", label: "hc-bg=#{plain}")], sandbox.hc_calls
    end
  
    it "端末を開けないと失敗する" do
      sandbox.hc_fails
  
      assert_equal 1, sandbox.hc_bg("start", "feat-foo-bar-web", "yarn").exit_code
    end
  end

  describe "wait <name> <url>" do
    it "URL が成功の状態で答えれば、そのまま終わる" do
      result = sandbox.hc_bg("wait", "feat-foo-bar-web", sandbox.answering_url)

      assert_equal 0, result.exit_code
    end

    it "URL が HC_BG_WAIT_SECONDS 秒のうちに答えなければ、端末の最後の出力を見せて失敗する" do
      sandbox.hc_prints_on_read("Failed to start proxy.\n")

      result = sandbox.hc_bg("wait", "feat-foo-bar-web", HcBgSandbox::NOBODY_ANSWERS, env: { "HC_BG_WAIT_SECONDS" => "1" })

      assert_equal 1, result.exit_code
      assert_includes result.stderr, "no answer at #{HcBgSandbox::NOBODY_ANSWERS}"
      assert_includes result.stderr, "Failed to start proxy."
      assert_equal [%w[read --lines 20 feat-foo-bar-web]], sandbox.hc_calls
    end
  end

  describe "restart <name>" do
    it "動いている端末を止め、同じコマンド・場所・名前で起動し直す" do
      argv = ["env", "HOSTS=.a,.b", "sh", "-c", "echo 'it works' $PORT"]
      sandbox.hc_knows(sandbox.terminal("t2", name: "feat-foo-bar-web", argv: argv))

      result = sandbox.hc_bg("restart", "feat-foo-bar-web")

      assert_equal "feat-foo-bar-web\n", result.stdout
      assert_equal [%w[kill t2], sandbox.run_call("feat-foo-bar-web", sandbox.project, *argv)], sandbox.hc_calls.last(2)
    end

    it "終わった端末は止めずに、アドレスの順でなく作った時刻がいちばん新しい物を起動し直す" do
      older_but_last_by_address = sandbox.terminal("tz", name: "feat-foo-bar-web", state: "finished", created_ms: 1, argv: ["old"])
      newer = sandbox.terminal("t10", name: "feat-foo-bar-web", state: "finished", created_ms: 2, argv: ["new"])
      sandbox.hc_knows(older_but_last_by_address, newer)

      sandbox.hc_bg("restart", "feat-foo-bar-web")

      refute_includes sandbox.hc_calls.map(&:first), "kill"
      assert_equal sandbox.run_call("feat-foo-bar-web", sandbox.project, "new"), sandbox.hc_calls.last
    end

    it "どのフォルダで打っても、名前で見つける" do
      sandbox.hc_knows(sandbox.terminal("t2", name: "feat-foo-bar-web"))

      result = sandbox.hc_bg("restart", "feat-foo-bar-web", cwd: sandbox.folder("elsewhere"))

      assert_equal 0, result.exit_code
      assert_equal sandbox.run_call("feat-foo-bar-web", sandbox.project, "yarn"), sandbox.hc_calls.last
    end

    it "引き継ぐ札は hc-bg の札だけ" do
      sandbox.hc_knows(sandbox.terminal("t2", name: "feat-foo-bar-web", labels: { "hc-bg" => sandbox.project, "wt" => "old" }))

      sandbox.hc_bg("restart", "feat-foo-bar-web")

      assert_equal sandbox.run_call("feat-foo-bar-web", sandbox.project, "yarn"), sandbox.hc_calls.last
    end

    it "hc-bg が起動していない端末は起動し直さない" do
      sandbox.hc_knows(sandbox.terminal("t2", name: "feat-foo-bar-web", labels: { "wt" => "old" }))

      result = sandbox.hc_bg("restart", "feat-foo-bar-web")

      assert_equal 1, result.exit_code
      assert_includes result.stderr, "nothing to restart"
      refute_includes sandbox.hc_calls.map(&:first), "run"
    end
  end

  describe "stop" do
    it "このプロジェクトで start した端末を止め、終わった物も含めて hc の記録から消す" do
      sandbox.hc_lists(live: ["t1"], all: ["t1", "t0"])

      result = sandbox.hc_bg("stop", cwd: sandbox.folder("Feat-Foo_bar", "apps"))

      assert_equal 0, result.exit_code
      label = "hc-bg=#{sandbox.project}"
      assert_equal [["ls", "--json", "--label", label], %w[kill t1],
                    ["ls", "--all", "--json", "--label", label], %w[rm t1], %w[rm t0]], sandbox.hc_calls
    end
  end

  it "-h と --help は、使い方を stdout に出して exit 0" do
    ["-h", "--help"].each do |option|
      result = sandbox.hc_bg(option)

      assert_equal 0, result.exit_code, option
      assert_includes result.stdout, "hc-bg start <name> <command>...", option
    end
  end

  it "引数が違えば、hc-bg: usage を stderr に出して exit 1" do
    [[], ["start"], ["start", "web"], ["wait", "name"], ["restart"], ["nonsense"]].each do |args|
      result = sandbox.hc_bg(*args)

      assert_equal 1, result.exit_code, args.inspect
      assert_includes result.stderr, "hc-bg: usage:", args.inspect
    end
  end
end
