require_relative "../../spec_helper"
require_relative "../../../test/support/peek_agent_sandbox"

RSpec.part do
  let(:sandbox) { PeekAgentSandbox.new }
  after { sandbox.cleanup }

  requirement "ペインが閉じられて落ちるとき、peek-agent は、いまのペインの端末の札 peek.origin を消す" do
    it "attach の最中に SIGHUP を受けても、映していた番号の札を消してから終わる" do
      sandbox.hc_hangs_up_on_attach("t1", "wren")

      sandbox.peek_agent("wren", env: { "HC_TERMINAL_ID" => "t9" })

      expect(sandbox.label_calls).to eq [%w[label t9 peek.origin=t1], %w[label t9 peek.origin=]]
    end
  end
end
