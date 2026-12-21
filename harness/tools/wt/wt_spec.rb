require_relative "../../test/spec_helper"
require_relative "../../../test/support/wt_sandbox"

# 理由: 端末（画面）につないだ時の出力は、コマンドの出力を並べる spec.md では書けない
RSpec.part do
  let(:sandbox) { WtSandbox.new }
  after { sandbox.cleanup }

  requirement "端末で動かしているとき、wt は、wt_prepare の間、ログの最後の行を画面に出す" do
    it "wt_prepare が出した行を、かかった秒数と並べて出し、JSON は標準出力に出す" do
      sandbox.recipe("wt_prepare() { echo downloading-gems; sleep 2; }\n")
      result = sandbox.wt_on_a_terminal("new", "feat/x")
      expect(result).to be_success, result.stderr
      expect(result.json["branch"]).to eq "feat/x"
      expect(result.stderr).to match(/\d+s downloading-gems/)
    end
  end
end
