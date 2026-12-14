require "minitest/autorun"
require_relative "../support/wt_recipe_sandbox"

describe ".wt.sh" do
  after { sandbox.cleanup }

  def hc_bg_call(folder, args)
    WtRecipeSandbox::HcBgCall.new(folder, args)
  end

  describe "toypo4store-web" do
    let(:sandbox) { WtRecipeSandbox.new("toypo4store-web") }

    it "決まった名前を、setup で worktree に、teardown の最初にメインへ向ける" do
      assert_equal [%w[web.toypo feat-a]], sandbox.run_wt_setup.switches
      teardown = sandbox.run_wt_teardown
      assert_equal 0, teardown.exit_code
      assert_equal ["portless-switch web.toypo http://localhost:3001", "hc-bg stop"], teardown.commands.last(2)
    end

    it "開いて使える URL と、そこへ向けるコマンドを出す" do
      result = sandbox.run_wt_setup
      assert_equal 0, result.exit_code
      assert_equal "http://web.toypo.localhost", result.info["url"]
      assert_equal "portless-switch web.toypo", result.info["switch"]
    end

    it "作業名つきの URL が応えるまで待ち、起動し直しは端末の名前で出す" do
      result = sandbox.run_wt_setup
      assert_includes result.hc_bg_calls, hc_bg_call("feat-a", "wait feat-a-store http://feat-a.web.toypo.localhost")
      assert_equal "hc-bg restart feat-a-store", result.info["restart"]
    end

    it "端末の名前は wt name と役から付ける" do
      result = sandbox.run_wt_setup
      assert_match(/\Astart feat-a-store /, result.hc_bg_calls.first.args)
    end
  end

  describe "toypo-api" do
    let(:sandbox) { WtRecipeSandbox.new("toypo-api") }

    it "決まった名前を、setup で worktree に、teardown の最初にメインへ向ける" do
      assert_equal [%w[api.toypo feat-a]], sandbox.run_wt_setup.switches
      teardown = sandbox.run_wt_teardown
      assert_equal 0, teardown.exit_code
      after_setup = teardown.commands.drop_while { !it.start_with?("portless-switch api.toypo http") }
      assert_equal ["portless-switch api.toypo http://localhost:3000", "hc-bg stop", "docker compose down -v"], after_setup
    end

    it "開いて使える URL と、そこへ向けるコマンドを出す" do
      result = sandbox.run_wt_setup
      assert_equal 0, result.exit_code
      assert_equal "http://api.toypo.localhost", result.info["url"]
      assert_equal "portless-switch api.toypo", result.info["switch"]
    end

    it "ポートは 20000・21000・22000 を wt free-port に渡して選ぶ" do
      result = sandbox.run_wt_setup
      assert_equal "localhost:20000", result.info["db"]
      assert_equal "localhost:21000", result.info["redis"]
      assert_equal "http://localhost:22000", result.info["local"]
    end

    it "Rails が応えるまで待ち、起動し直しは端末の名前で出す" do
      result = sandbox.run_wt_setup
      assert_includes result.hc_bg_calls, hc_bg_call("feat-a", "wait feat-a-rails http://localhost:22000")
      assert_equal "hc-bg restart feat-a-rails", result.info["restart"]
    end
  end

  describe "toypo-lma-builder" do
    let(:sandbox) { WtRecipeSandbox.new("toypo-lma-builder") }

    it "url は決まった名前で、setup で worktree に、teardown でメインへ向ける" do
      setup = sandbox.run_wt_setup
      assert_equal "http://lma.toypo.localhost", setup.info["url"]
      assert_equal [%w[lma.toypo feat-a]], setup.switches
      assert_includes sandbox.run_wt_teardown.commands, "portless-switch lma.toypo http://localhost:5173"
    end

    it "開発サーバーは apps/core-spa で起動し、作業名つきの URL が応えるまで待つ" do
      result = sandbox.run_wt_setup
      assert_equal 0, result.exit_code
      assert_equal "core-spa", result.hc_bg_calls.first.folder
      assert_includes result.hc_bg_calls, hc_bg_call("feat-a", "wait feat-a-lma http://feat-a.lma.toypo.localhost")
      assert_equal "hc-bg restart feat-a-lma", result.info["restart"]
    end
  end
end
