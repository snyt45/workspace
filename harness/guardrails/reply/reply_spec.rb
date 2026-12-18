require_relative "../../spec_helper"
require_relative "../../../test/support/reply_sandbox"

RSpec.part do
  let(:sandbox) { ReplySandbox.new }
  let(:good) { "確かめました（`mise run test` → `ok wt 5/5`）。" }
  let(:bad) { "確かめました（`mise run test` → `ok wt 9/9`）。" }

  before do
    sandbox.records(sandbox.user_says("wt のテストを回して"), *sandbox.bash_run("toolu_A", "mise run test", "[test] ok wt 5/5\n"))
  end
  after { sandbox.cleanup }

  requirement "「確かめた」と言う行に、会話の記録と合う根拠を付けさせる" do
    it "確かめた・確認したの形は、根拠が無ければどれも止まる" do
      ["wt のテストを確かめました。", "テストも確認しました。", "動作は確認済み。",
       "確かめた。", "確認した、動いている。", "確かめたところ、動いていました。"].each do |reply|
        verdicts = sandbox.verdicts(reply)
        expect(verdicts.score).to eq("0/1"), reply
        expect(verdicts.failures).to eq([["根拠なし", reply]]), reply
      end
    end

    it "同じ行の「」の外にある語は、主張として見る" do
      quoted_ok = "「結論」を確かめました（`mise run test` → `ok wt 5/5`）。"
      expect(sandbox.verdicts("「結論」の節で確かめました。").failures).to eq [["根拠なし", "「結論」の節で確かめました。"]]
      expect(sandbox.verdicts("「確かめた、は…」と書いて、確かめました。").failures).to eq [["根拠なし", "「確かめた、は…」と書いて、確かめました。"]]
      expect(sandbox.verdicts(quoted_ok)).to eq ReplySandbox::Verdicts.new("1/1", [])
    end

    it "「」を除いた後ろに句読点が無くても、主張の語は残る" do
      expect(sandbox.verdicts("確かめた「結果」。").failures).to eq [["根拠なし", "確かめた「結果」。"]]
    end

    it "2行以上の返答は、主張の行ごとに判定する" do
      reply = "wt のテストを確かめました（`mise run test` → `ok wt 5/5`）。\n入口は4つです。\nlint も確認しました。\n"
      verdicts = sandbox.verdicts(reply)
      expect(verdicts.score).to eq "1/2"
      expect(verdicts.failures).to eq [["根拠なし", "lint も確認しました。"]]
    end

    it "根拠の無い行の次の行も判定する" do
      verdicts = sandbox.verdicts("確かめました。\nlint も確認しました。")
      expect(verdicts.score).to eq "0/2"
      expect(verdicts.failures).to eq [["根拠なし", "確かめました。"], ["根拠なし", "lint も確認しました。"]]
    end

    it "コマンドと出力は、同じ1回の実行から取る" do
      sandbox.records(*sandbox.bash_run("A", "mise run check:a", "ok a 1/1"), *sandbox.bash_run("B", "mise run check:b", "ok b 2/2"))
      same = sandbox.verdicts("確かめました（`mise run check:b` → `ok b 2/2`）。")
      crossed = sandbox.verdicts("確かめました（`mise run check:a` → `ok b 2/2`）。")
      both = sandbox.verdicts("確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok b 2/2`）。")
      half = sandbox.verdicts("確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok a 1/1`）。")
      expect([same, crossed, both, half].map(&:score)).to eq ["1/1", "0/1", "1/1", "0/1"]
      expect(half.failures.first.first).to eq "照合できない"
    end

    it "根拠になるのは Bash の実行だけで、ほかの道具の実行は合わない" do
      sandbox.records(sandbox.tool_use("R", "Read", { "command" => "mise run check:r" }), sandbox.tool_result("R", "ok r 3/3"))
      expect(sandbox.verdicts("確かめました（`mise run check:r` → `ok r 3/3`）。").failures)
        .to eq [["照合できない", "確かめました（`mise run check:r` → `ok r 3/3`）。"]]
    end

    it "出力の文字の切れ端は、空白を除いてつなげる" do
      text_pieces = [{ "type" => "text", "text" => "ok  n\n 4/4" }, "文字列", { "type" => "text" }, { "type" => "text", "text" => "!" }]
      sandbox.records(*sandbox.bash_run("N", "mise run check:n", text_pieces))
      expect(sandbox.verdicts("確かめました（`mise run check:n` → `okn4/4!`）。").score).to eq "1/1"
    end

    it "コマンドの無い Bash の実行は、どのコマンドの引用とも合わない" do
      sandbox.records(sandbox.tool_use("E", "Bash", {}), sandbox.tool_result("E", "ok e"))
      result = sandbox.check("確かめました（`X` → `ok e`）。")
      expect(result.exit_code).to eq 0
      expect(result.json["reason"]).to include("- 照合できない: 確かめました（`X` → `ok e`）。")
    end

    it "結果の中身が null の実行は、出力が空になる" do
      sandbox.records(*sandbox.bash_run("N", "ls", nil))
      expect(sandbox.verdicts("確かめました（`ls` → `x`）。").score).to eq "0/1"
      expect(sandbox.verdicts("確かめました（`ls` → ` `）。").score).to eq "1/1"
    end

    it "形の崩れた記録は読み飛ばし、後ろの正しい記録は使う" do
      odd = { "type" => "assistant", "message" => { "content" => ["文字列の要素"] } }
      sandbox.records(odd, { "type" => "user", "message" => { "content" => nil } }, { "type" => "user", "message" => nil },
                      { "type" => "system" }, sandbox.user_says("文字列だけの発話"), *sandbox.bash_run("M", "mise run test", "ok wt 5/5"))
      expect(sandbox.verdicts(good).score).to eq "1/1"
    end
  end

  requirement "主張でない言い方と、壊れた入力で、作業を止めない" do
    it "「確かめたこと」のように名詞になる形は、主張として見ない" do
      table = "| 返答の形 | 決まった順（結論 → 決めてほしいこと → 確かめたこと → 確認したこと → 用語） |"
      [table, "- 「確かめたこと」の節に、実行した結果を書く", "確かめたコマンドも出力もないので、確かめていません。",
       "私がどう確かめたかの細部は省きます。", "確かめたことを書いた。"].each do |reply|
        expect(sandbox.check(reply).json).to be_nil, reply
      end
    end

    it "「」の中だけにある語は、主張として見ない" do
      ["「確かめた」と言ってよいのは、検査が ok を返したときだけ。", "「確かめた、と書いた行」は対象です。",
       "「確かめました。」と書きます。", "「確認済み」の欄を見る。", "「確かめた、」と「確認した。」の違い"].each do |reply|
        expect(sandbox.check(reply).json).to be_nil, reply
      end
    end

    it "字下げしたコードの囲みの中は見ない" do
      expect(sandbox.check("  ```\n確かめました\n  ```\n").json).to be_nil
    end

    it "主張の行が無ければ、何も出さずに終わる" do
      [sandbox.check("入口は4つです。"), sandbox.check(nil), sandbox.check_without_reply].each do |result|
        expect(result.exit_code).to eq 0
        expect(result.stdout).to eq ""
      end
    end

    it "壊れた入力は、stderr に1行出して exit 1（Claude Code は止めない）" do
      result = sandbox.run_with_stdin("JSON ではない")
      expect(result.exit_code).to eq 1
      expect(result.stdout).to eq ""
      expect(result.stderr).to start_with("reply/hook: ")
      expect(result.stderr.count("\n")).to eq(1), result.stderr
    end
  end

  requirement "同じ返事を止め続けない" do
    it "続けて2回目は止めず、通らない行を画面にだけ出す" do
      result = sandbox.check(bad, stop_hook_active: true)
      expect(sandbox.json_without_time(result)).to eq({ "systemMessage" => "【guardrails/reply】check 0/1 (NNms) ✗\n- 照合できない: #{bad}" })
    end
  end

  requirement "結果は短く、1回だけ出す" do
    it "全部通れば、件数と時間と ✓ を画面に1行だけ出す" do
      result = sandbox.check(good)
      expect(result.exit_code).to eq 0
      expect(result.json["systemMessage"]).to match(/\A【guardrails\/reply】check 1\/1 \(\d+ms\) ✓\z/)
      expect(sandbox.json_without_time(result)).to eq({ "systemMessage" => "【guardrails/reply】check 1/1 (NNms) ✓" })
    end

    it "通らない行があれば、止めて、その行と理由と書き直し方をモデルに返す" do
      result = sandbox.check(bad)
      json = sandbox.json_without_time(result)
      expect(result.exit_code).to eq 0
      expect(json.keys).to eq %w[systemMessage decision reason]
      expect(json.values_at("systemMessage", "decision")).to eq ["【guardrails/reply】check 0/1 (NNms) ✗", "block"]
      expect(json["reason"]).to start_with("【guardrails/reply】No evidence for lines that say you checked:\n- 照合できない: #{bad}\n")
      expect(json["reason"]).to include("`コマンド` → `出力の一部`")
      expect(json["reason"]).to include("（guardrails/reply の指摘で直す）")
    end

    it "通った数と全体の数を出し、通らない行だけを前後の空白を除いて並べる" do
      json = sandbox.json_without_time(sandbox.check("  #{good}\n#{bad}\n確認しました。"))
      expect(json["systemMessage"]).to eq "【guardrails/reply】check 1/3 (NNms) ✗"
      expect(json["reason"]).to include("- 照合できない: #{bad}\n- 根拠なし: 確認しました。")
      expect(json["reason"]).not_to include(good)
    end

    it "日本語は \\u に直さず、改行で終わる1行の JSON で出す" do
      [sandbox.check(good), sandbox.check(bad), sandbox.check(bad, stop_hook_active: true)].each do |result|
        expect(result.stdout).to include("check")
        expect(result.stdout).not_to include("\\u")
        expect(result.stdout.count("\n")).to eq 1
      end
    end

    it "--help で、根拠の形・合格の条件・対象・結果を出す" do
      result = sandbox.run_with_stdin("", "--help")
      expect(result.exit_code).to eq 0
      %w[根拠の形 合格の条件 対象 結果].each { expect(result.stdout).to include(it) }
    end
  end
end
