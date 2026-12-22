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

  requirement "前置きや毎回の申し出の決まり文句があると、reply は、外れた行を示して差し戻す" do
    it "差し戻す" do
      line = "結論から言うと、必要なら調整します。"
      result = reply_hook(line)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::NihongoRules::FILLER_RULE, line, Reply::Answer::NIHONGO_REQUEST)
    end
  end

  requirement "コードの囲みの中は、reply は、調べない" do
    it "通す" do
      reply = "例です。\n```\n確かめました。\n```"
      expect(verdict(reply_hook(reply))).to eq :pass
    end
  end

  requirement "引用の中の書き方は、reply は、調べない" do
    it "通す" do
      expect(verdict(reply_hook("> 結論から言うと、**動きます**。"))).to eq :pass
    end
  end

  requirement "表の中の書き方は、reply は、調べない" do
    it "通す" do
      expect(verdict(reply_hook("| 結論から言うと | **動く** |"))).to eq :pass
    end
  end

  requirement "インラインコードの中の決まり文句は、reply は、調べない" do
    it "通す" do
      expect(verdict(reply_hook("`参考になれば` は探しました。"))).to eq :pass
    end
  end

  requirement "インラインコードの中の太字は、reply は、調べない" do
    it "通す" do
      expect(verdict(reply_hook("原因は `**キャッシュ**` の置き換えでした。"))).to eq :pass
    end
  end

  requirement "短い返事に太字があると、reply は、外れた行を示して差し戻す" do
    it "差し戻す" do
      line = "原因は **キャッシュの古さ** でした。"
      result = reply_hook(line)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::NihongoRules::BOLD_RULE, line)
    end
  end

  requirement "箇条書きがある返事なら、reply は、太字を調べない" do
    it "通す" do
      list = "直した所は次の2つです。\n- **入口**: 1つにした\n- **出口**: 2つにした"
      expect(verdict(reply_hook(list))).to eq :pass
    end
  end

  requirement "300字を超える返事なら、reply は、太字を調べない" do
    it "通す" do
      long = "**太字**" + "あ" * Reply::NihongoRules::SHORT_REPLY
      expect(verdict(reply_hook(long))).to eq :pass
    end
  end

  requirement "外せる読点のある文が5つ以上あると、reply は、外れた文を示して差し戻す" do
    it "差し戻す" do
      sentences = ["今日は、資料を送ります。", "明日は、確認します。", "来週は、まとめます。", "再来週は、見直します。", "今月は、終わります。"]
      result = reply_hook(sentences.join("\n"))
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::NihongoRules::COMMA_RULE, sentences.first)
    end
  end

  requirement "外せる読点のある文が4つなら、reply は、読点で差し戻さない" do
    it "通す" do
      sentences = ["今日は、資料を送ります。", "明日は、確認します。", "来週は、まとめます。", "再来週は、見直します。"]
      expect(verdict(reply_hook(sentences.join("\n")))).to eq :pass
    end
  end

  requirement "日本語でない返事なら、reply は、書き方の決まりを当てはめない" do
    it "通す" do
      expect(verdict(reply_hook("The answer is **yes**."))).to eq :pass
    end
  end

  requirement "根拠と2種類の書き方が外れると、reply は、1回の差し戻しに並べる" do
    it "差し戻す" do
      line = "結論から言うと、**確かめました**。"
      result = reply_hook(line)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::NO_EVIDENCE, Reply::NihongoRules::FILLER_RULE, Reply::NihongoRules::BOLD_RULE, Reply::Answer::EVIDENCE_REQUEST, Reply::Answer::NIHONGO_REQUEST, line)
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
