require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  let(:world) { Sandbox.new }
  after { world.cleanup }

  def reply_hook(reply, runs: [["mise run test", "ok wt 5/5"]], stop_hook_active: false)
    records = runs.each_with_index.flat_map do |(command, output), index|
      id = "toolu_#{index}"
      [
        { type: "assistant", message: { content: [{ type: "tool_use", id:, name: "Bash", input: { command: } }] } },
        { type: "user", message: { content: [{ type: "tool_result", tool_use_id: id, content: output }] } }
      ]
    end
    world.write("transcript.jsonl", records.map { "#{JSON.generate(it)}\n" }.join)
    input = { transcript_path: world.path("transcript.jsonl"), last_assistant_message: reply }
    input[:stop_hook_active] = true if stop_hook_active
    world.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "reply", input: input.to_json)
  end

  def verdict(result)
    raise "broken: exit #{result.exit_code}: #{result.output}" unless result.exit_code.zero? && result.stderr.empty?
    return :pass if result.output.empty?

    json = result.json
    raise "broken: #{result.output}" unless json.is_a?(Hash)
    return :block if json["decision"] == "block"
    raise "broken: #{result.output}" if json.key?("decision")
    return :notify if json.size == 1 && json.values.all? { it.is_a?(String) && !it.empty? }

    raise "broken: #{result.output}"
  end

  def reason(result) = result.json.fetch("reason")
  def checked(command, output = "ok wt 5/5") = "確かめました（`#{command}` → `#{output}`）。"

  requirement "「確かめた」と言う行に根拠が無いと、reply は、根拠の無い行として差し戻す" do
    it "差し戻す" do
      line = "wt のテストを確かめました。"
      result = reply_hook(line)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::NO_EVIDENCE, line, Reply::Answer::EVIDENCE_REQUEST)
    end
  end

  requirement "根拠が会話の実行と合うと、reply は、差し戻さずに知らせて通す" do
    it "知らせて通す" do
      expect(verdict(reply_hook(checked("mise run test")))).to eq :notify
    end
  end

  requirement "根拠の出力が会話の実行と合わないと、reply は、通らない行と直し方を返して差し戻す" do
    it "差し戻す" do
      line = checked("mise run test", "ok wt 9/9")
      result = reply_hook(line)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::MISMATCH, line, Reply::Answer::EVIDENCE_REQUEST, Reply::Answer::REWRITE_NOTE)
    end
  end

  requirement "複数の主張のうち一部だけ根拠が無いと、reply は、根拠の無い行だけを差し戻す" do
    it "根拠の無い行だけ差し戻す" do
      good = checked("mise run test")
      bad = "lint も確認しました。"
      result = reply_hook("#{good}\n#{bad}")
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(bad)
      expect(reason(result)).not_to include(good)
    end
  end

  requirement "コマンドと出力が別々の実行からなら、reply は、根拠として認めない" do
    it "照合できない" do
      line = checked("mise run check:a", "ok b 2/2")
      result = reply_hook(line, runs: [["mise run check:a", "ok a 1/1"], ["mise run check:b", "ok b 2/2"]])
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::MISMATCH, line)
    end
  end

  requirement "出力が文字の切れ端に分かれていても、reply は、つなげて照合する" do
    it "知らせて通す" do
      output = [{ type: "text", text: "ok  n\n 4/4" }, "文字列", { type: "text" }, { type: "text", text: "!" }]
      result = reply_hook(checked("mise run check:n", "okn4/4!"), runs: [["mise run check:n", output]])
      expect(verdict(result)).to eq :notify
    end
  end

  requirement "差し戻した直後にもう一度終えると、reply は、止めずに画面へ知らせるだけにする" do
    it "知らせて通す" do
      line = checked("mise run test", "ok wt 9/9")
      result = reply_hook(line, stop_hook_active: true)
      expect(verdict(result)).to eq :notify
      expect(result.output).to include(Reply::Evidence::MISMATCH, line)
    end
  end

  requirement "コードの囲みの中は、reply は、調べない" do
    it "通す" do
      reply = "例です。\n```\n確かめました。\n```"
      expect(verdict(reply_hook(reply))).to eq :pass
    end
  end

  requirement "読点と太字と前置きのある返事でも、reply は、差し戻さない" do
    it "通す" do
      expect(verdict(reply_hook("結論から言うと、今日は、**動きます**。"))).to eq :pass
    end
  end

  requirement "「」の中だけの「確かめた」は、reply は、主張として見ない" do
    it "通す" do
      expect(verdict(reply_hook("「確かめました。」と書きます。"))).to eq :pass
    end
  end

  requirement "「確かめたこと」のような名詞の形は、reply は、主張として見ない" do
    it "通す" do
      expect(verdict(reply_hook("確かめたことを書いた。"))).to eq :pass
    end
  end
end
