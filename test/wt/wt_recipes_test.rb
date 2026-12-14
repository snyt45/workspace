require "minitest/autorun"
require_relative "../support/wt_recipe_sandbox"

describe ".wt.sh" do
  after { sandbox.cleanup }

  def hc_bg_call(folder, args)
    WtRecipeSandbox::HcBgCall.new(folder, args)
  end

  def switches(run) = run.commands.grep(/\Aportless-switch /)

  { "toypo4store-web" => ["web.toypo", "store"], "toypo-api" => ["api.toypo", "rails"], "toypo-lma-builder" => ["lma.toypo", "lma"] }.each do |repository, (app, role)|
    describe repository do
      let(:sandbox) { WtRecipeSandbox.new(repository) }

      it "start は作業名つきの URL が応えるまで待ってから、決まった名前を向ける" do
        started = sandbox.call("wt_start")
        assert_equal 0, started.exit_code
        assert_includes started.hc_bg_calls.map(&:args), "wait feat-a-#{role} http://feat-a.#{app}.localhost"
        assert_equal ["portless-switch #{app} feat-a"], switches(started)
        assert_operator started.commands.index { it.start_with?("hc-bg wait") }, :<, started.commands.index { it.start_with?("portless-switch") }
      end

      it "start は、決まった名前の URL と起動し直すコマンドを出す" do
        info = sandbox.call("wt_start").info
        assert_equal "http://#{app}.localhost", info["url"]
        assert_equal "portless-switch #{app}", info["switch"]
        assert_equal "hc-bg restart feat-a-#{role}", info["restart"]
      end

      it "stop は決まった名前を戻してから端末を止め、コンテナには触らない" do
        stopped = sandbox.call("wt_stop")
        assert_equal ["portless-switch #{app} --stopped feat-a", "hc-bg stop"], stopped.commands
      end
    end
  end

  describe "toypo-api のポート" do
    let(:sandbox) { WtRecipeSandbox.new("toypo-api") }

    it "prepare は 20000・21000・22000 を wt free-port に渡して選び、start はそのポートで起動する" do
      run = sandbox.call("wt_prepare", "wt_start")
      assert_equal "localhost:20000", run.info["db"]
      assert_equal "localhost:21000", run.info["redis"]
      assert_equal "http://localhost:22000", run.info["local"]
      assert_includes run.hc_bg_calls.first.args, "--app-port 22000"
    end

    it ".env に DEFAULT_URL が無ければ 3000 で起動する" do
      assert_includes sandbox.call("wt_start").hc_bg_calls.first.args, "--app-port 3000"
    end

    it "cleanup はコンテナと volume を消す" do
      assert_equal ["docker compose down -v"], sandbox.call("wt_cleanup").commands
    end
  end

  describe "toypo-lma-builder の場所" do
    let(:sandbox) { WtRecipeSandbox.new("toypo-lma-builder") }

    it "開発サーバーは apps/core-spa で起動する" do
      assert_equal "core-spa", sandbox.call("wt_start").hc_bg_calls.first.folder
    end
  end
end
