require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "ask_ai_contract_check"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  let(:envelope) { { "type" => "result", "subtype" => "success", "is_error" => false, "result" => "", "structured_output" => { "answer" => "ok" } } }
  let(:same_as_fake) { { envelope:, read: { "answer" => "ok" } } }

  def contract_with(answer) = AskAiContract::Contract.new(real_answer: -> { answer })

  def fake_claude_says(reply)
    sandbox.fake_claude(roles: { "# 役: 試験" => "trial" })
    sandbox.write("ai/trial.json", reply)
    sandbox.run([sandbox.path("bin/claude")], input: "# 役: 試験\n")
  end

  requirement "本物と偽物の答えが同じ形なら、ask_ai_contract は、違いを返さない" do
    it "返さない" do
      expect(contract_with(same_as_fake).differences).to eq []
    end
  end

  requirement "包みのキーの値の型が違うと、ask_ai_contract は、キーの名前と両方の型を返す" do
    it "返す" do
      changed = same_as_fake.merge(envelope: envelope.merge("is_error" => "no", "result" => nil))
      expect(contract_with(changed).differences).to eq [
        "envelope key is_error: real String, fake FalseClass",
        "envelope key result: real missing, fake String",
      ]
    end
  end

  requirement "AskAi が読む答えのキーが違うと、ask_ai_contract は、両方のキーを返す" do
    it "返す" do
      changed = same_as_fake.merge(read: { "reply" => "ok" })
      expect(contract_with(changed).differences).to eq ["AskAi reads keys [\"reply\"] from the real claude and [\"answer\"] from the fake"]
    end
  end

  requirement "ask_ai_contract は、違いが無ければ 0 で same を出し、違いが出たら 1 で違いを出し、本物に問えなければ 2 で理由を出して終わる" do
    it "終わる" do
      same = AskAiContract::Cli.new([], contract: contract_with(same_as_fake))
      expect { expect(same.call).to eq 0 }.to output("same\n").to_stdout
      different = AskAiContract::Cli.new([], contract: contract_with(same_as_fake.merge(read: {})))
      expect { expect(different.call).to eq 1 }.to output(/AskAi reads keys/).to_stdout
      unreachable = Object.new.tap { |contract| contract.define_singleton_method(:differences) { raise AskAi::Error, "claude call failed" } }
      expect { expect(AskAiContract::Cli.new([], contract: unreachable).call).to eq 2 }.to output("ask_ai_contract: claude call failed\n").to_stderr
    end
  end

  requirement "ask_ai_contract は、答えが包みを持たない JSON のとき、比べる相手の偽物の claude が、本物と同じ包みで返すことを確かめる" do
    it "包む" do
      result = fake_claude_says(%({"answer":"ok"}))
      expect(JSON.parse(result.stdout)).to eq envelope
    end
  end

  requirement "ask_ai_contract は、答えが包みを持つ JSON か JSON でない物のとき、比べる相手の偽物の claude が、包み直さず返すことを確かめる" do
    it "そのまま返す" do
      wrapped = %({"type":"result","structured_output":{"answer":"ok"}})
      expect(fake_claude_says(wrapped).stdout).to eq wrapped
      expect(fake_claude_says("not json").stdout).to eq "not json"
    end
  end
end
