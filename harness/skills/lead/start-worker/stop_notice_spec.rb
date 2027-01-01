require "json"
require_relative "../../../test/spec_helper"
require_relative "../../../test/sandbox"

RSpec.part do
  SCRIPT = File.join(Sandbox::DOTFILES, "harness/skills/lead/start-worker/stop_notice.rb")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def bash(command, output: "")
    @count = (@count || 0) + 1
    id = "toolu_#{@count}"
    result = { type: "tool_result", tool_use_id: id, content: output }
    [{ type: "assistant", message: { content: [{ type: "tool_use", id:, name: "Bash", input: { command: } }] } },
     { type: "user", message: { content: [result] } }]
  end

  def notice(records)
    sandbox.fake_command("hc", replies: { "get T1 --json" => JSON.generate("labels" => { "lead" => "T0" }) })
    sandbox.write("transcript.jsonl", records.map { "#{JSON.generate(it)}\n" }.join)
    sandbox.run([SCRIPT, "moss", "T9"], input: JSON.generate("transcript_path" => sandbox.path("transcript.jsonl")), env: { "HC_TERMINAL_ID" => "T1" })
  end

  def hc_sends = sandbox.calls("hc").select { it.first == "send" }

  requirement "start-worker は、作業者がリードへ連絡せずに止まった時は、止まった知らせを1回送る" do
    it "リードへ送らずに終わった会話では、今のリードに moss stopped を送る" do
      result = notice([{ type: "user", message: { content: "作業A" } }, *bash("gate check")])
      expect(result.exit_code).to eq(0), result.output
      expect(hc_sends).to eq([["send", "T0", "moss stopped"]])
    end
  end

  requirement "start-worker は、作業者がリードへ hc send で連絡して止まった時は、止まった知らせを送らない" do
    it "リードへ送った後の会話では、止まった知らせを送らない" do
      result = notice([{ type: "user", message: { content: "作業A" } }, *bash("hc send T0 '完了しました'", output: JSON.generate("started" => true))])
      expect(result.exit_code).to eq(0), result.output
      expect(hc_sends).to eq([])
    end
  end
end
