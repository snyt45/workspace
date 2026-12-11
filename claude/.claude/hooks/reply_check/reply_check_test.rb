require "minitest/autorun"
require_relative "../support/reply_check_sandbox"

describe "reply_check" do
  GOOD = "確かめました（`mise run test` → `ok wt 5/5`）。".freeze
  BAD = "確かめました（`mise run test` → `ok wt 9/9`）。".freeze

  let(:sandbox) { ReplyCheckSandbox.new }

  before do
    sandbox.records(sandbox.user_says("wt のテストを回して"), *sandbox.bash_run("toolu_A", "mise run test", "[test] ok wt 5/5\n"))
  end
  after { sandbox.cleanup }

  describe "主張の行の見つけ方" do
    it "確かめた・確認したの形は、根拠が無ければどれも止まる" do
      ["wt のテストを確かめました。", "テストも確認しました。", "動作は確認済み。",
       "確かめた。", "確認した、動いている。", "確かめたところ、動いていました。"].each do |reply|
        verdicts = sandbox.verdicts(reply)

        assert_equal "0/1", verdicts.score, reply
        assert_equal [["根拠なし", reply]], verdicts.failures, reply
      end
    end

    it "「確かめたこと」のように名詞になる形は、主張として見ない" do
      table = "| 返答の形 | 決まった順（結論 → 決めてほしいこと → 確かめたこと → 確認したこと → 用語） |"
      [table, "- 「確かめたこと」の節に、実行した結果を書く", "確かめたコマンドも出力もないので、確かめていません。",
       "私がどう確かめたかの細部は省きます。", "確かめたことを書いた。"].each do |reply|
        result = sandbox.reply_check(reply)

        assert_nil result.json, reply
      end
    end

    it "「」の中だけにある語は、主張として見ない" do
      ["「確かめた」と言ってよいのは、検査が ok を返したときだけ。", "「確かめた、と書いた行」は対象です。",
       "「確かめました。」と書きます。", "「確認済み」の欄を見る。", "「確かめた、」と「確認した。」の違い"].each do |reply|
        result = sandbox.reply_check(reply)

        assert_nil result.json, reply
      end
    end

    it "同じ行の「」の外にある語は、主張として見る" do
      quoted_ok = "「結論」を確かめました（`mise run test` → `ok wt 5/5`）。"

      assert_equal [["根拠なし", "「結論」の節で確かめました。"]], sandbox.verdicts("「結論」の節で確かめました。").failures
      assert_equal [["根拠なし", "「確かめた、は…」と書いて、確かめました。"]], sandbox.verdicts("「確かめた、は…」と書いて、確かめました。").failures
      assert_equal ReplyCheckSandbox::Verdicts.new("1/1", []), sandbox.verdicts(quoted_ok)
    end

    it "「」を除いた後ろに句読点が無くても、主張の語は残る" do
      verdicts = sandbox.verdicts("確かめた「結果」。")

      assert_equal [["根拠なし", "確かめた「結果」。"]], verdicts.failures
    end

    it "字下げしたコードの囲みの中は見ない" do
      result = sandbox.reply_check("  ```\n確かめました\n  ```\n")

      assert_nil result.json
    end
  end

  describe "根拠の照合" do
    it "2行以上の返答は、主張の行ごとに判定する" do
      reply = "wt のテストを確かめました（`mise run test` → `ok wt 5/5`）。\n入口は4つです。\nlint も確認しました。\n"

      verdicts = sandbox.verdicts(reply)

      assert_equal "1/2", verdicts.score
      assert_equal [["根拠なし", "lint も確認しました。"]], verdicts.failures
    end

    it "根拠の無い行の次の行も判定する" do
      verdicts = sandbox.verdicts("確かめました。\nlint も確認しました。")

      assert_equal "0/2", verdicts.score
      assert_equal [["根拠なし", "確かめました。"], ["根拠なし", "lint も確認しました。"]], verdicts.failures
    end

    it "コマンドと出力は、同じ1回の実行から取る" do
      sandbox.records(*sandbox.bash_run("A", "mise run check:a", "ok a 1/1"), *sandbox.bash_run("B", "mise run check:b", "ok b 2/2"))

      same = sandbox.verdicts("確かめました（`mise run check:b` → `ok b 2/2`）。")
      crossed = sandbox.verdicts("確かめました（`mise run check:a` → `ok b 2/2`）。")
      both = sandbox.verdicts("確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok b 2/2`）。")
      half = sandbox.verdicts("確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok a 1/1`）。")

      assert_equal ["1/1", "0/1", "1/1", "0/1"], [same, crossed, both, half].map(&:score)
      assert_equal "照合できない", half.failures.first.first
    end

    it "根拠になるのは Bash の実行だけで、ほかの道具の実行は合わない" do
      sandbox.records(sandbox.tool_use("R", "Read", { "command" => "mise run check:r" }), sandbox.tool_result("R", "ok r 3/3"))

      assert_equal [["照合できない", "確かめました（`mise run check:r` → `ok r 3/3`）。"]],
                   sandbox.verdicts("確かめました（`mise run check:r` → `ok r 3/3`）。").failures
    end

    it "出力の文字の切れ端は、空白を除いてつなげる" do
      text_pieces = [{ "type" => "text", "text" => "ok  n\n 4/4" }, "文字列", { "type" => "text" }, { "type" => "text", "text" => "!" }]
      sandbox.records(*sandbox.bash_run("N", "mise run check:n", text_pieces))

      assert_equal "1/1", sandbox.verdicts("確かめました（`mise run check:n` → `okn4/4!`）。").score
    end

    it "コマンドの無い Bash の実行は、どのコマンドの引用とも合わない" do
      sandbox.records(sandbox.tool_use("E", "Bash", {}), sandbox.tool_result("E", "ok e"))

      result = sandbox.reply_check("確かめました（`X` → `ok e`）。")

      assert_equal 0, result.exit_code
      assert_includes result.json["reason"], "- 照合できない: 確かめました（`X` → `ok e`）。"
    end

    it "結果の中身が null の実行は、出力が空になる" do
      sandbox.records(*sandbox.bash_run("N", "ls", nil))

      assert_equal "0/1", sandbox.verdicts("確かめました（`ls` → `x`）。").score
      assert_equal "1/1", sandbox.verdicts("確かめました（`ls` → ` `）。").score
    end

    it "形の崩れた記録は読み飛ばし、後ろの正しい記録は使う" do
      odd = { "type" => "assistant", "message" => { "content" => ["文字列の要素"] } }
      sandbox.records(odd, { "type" => "user", "message" => { "content" => nil } }, { "type" => "user", "message" => nil },
                 { "type" => "system" }, sandbox.user_says("文字列だけの発話"), *sandbox.bash_run("M", "mise run test", "ok wt 5/5"))

      assert_equal "1/1", sandbox.verdicts(GOOD).score
    end
  end

  describe "出力" do
    it "壊れた入力は、stderr に1行出して exit 1（Claude Code は止めない）" do
      result = sandbox.run_with_stdin("JSON ではない")

      assert_equal 1, result.exit_code
      assert_equal "", result.stdout
      assert result.stderr.start_with?("reply_check: "), result.stderr
      assert_equal 1, result.stderr.count("\n"), result.stderr
    end

    it "主張の行が無ければ、何も出さずに終わる" do
      [sandbox.reply_check("入口は4つです。"), sandbox.reply_check(nil), sandbox.reply_check_without_reply].each do |result|
        assert_equal 0, result.exit_code
        assert_equal "", result.stdout
      end
    end

    it "全部通れば、件数と時間と ✓ を画面に1行だけ出す" do
      result = sandbox.reply_check(GOOD)

      assert_equal 0, result.exit_code
      assert_match(/\A【hook reply_check】check 1\/1 \(\d+ms\) ✓\z/, result.json["systemMessage"])
      assert_equal({ "systemMessage" => "【hook reply_check】check 1/1 (NNms) ✓" }, sandbox.json_without_time(result))
    end

    it "通らない行があれば、止めて、その行と理由と書き直し方をモデルに返す" do
      result = sandbox.reply_check(BAD)

      json = sandbox.json_without_time(result)
      assert_equal 0, result.exit_code
      assert_equal %w[systemMessage decision reason], json.keys
      assert_equal ["【hook reply_check】check 0/1 (NNms) ✗", "block"], json.values_at("systemMessage", "decision")
      assert json["reason"].start_with?("【hook reply_check】No evidence for lines that say you checked:\n- 照合できない: #{BAD}\n"), json["reason"]
      assert_includes json["reason"], "`コマンド` → `出力の一部`"
      assert_includes json["reason"], "（hook reply_check の指摘で直す）"
    end

    it "続けて2回目は止めず、通らない行を画面にだけ出す" do
      result = sandbox.reply_check(BAD, stop_hook_active: true)

      assert_equal({ "systemMessage" => "【hook reply_check】check 0/1 (NNms) ✗\n- 照合できない: #{BAD}" }, sandbox.json_without_time(result))
    end

    it "通った数と全体の数を出し、通らない行だけを前後の空白を除いて並べる" do
      result = sandbox.reply_check("  #{GOOD}\n#{BAD}\n確認しました。")

      json = sandbox.json_without_time(result)
      assert_equal "【hook reply_check】check 1/3 (NNms) ✗", json["systemMessage"]
      assert_includes json["reason"], "- 照合できない: #{BAD}\n- 根拠なし: 確認しました。"
      refute_includes json["reason"], GOOD
    end

    it "日本語は \\u に直さず、改行で終わる1行の JSON で出す" do
      [sandbox.reply_check(GOOD), sandbox.reply_check(BAD), sandbox.reply_check(BAD, stop_hook_active: true)].each do |result|
        assert_includes result.stdout, "check"
        refute_includes result.stdout, "\\u"
        assert_equal 1, result.stdout.count("\n")
      end
    end

    it "--help で、根拠の形・合格の条件・対象・結果を出す" do
      result = sandbox.run_with_stdin("", "--help")

      assert_equal 0, result.exit_code
      %w[根拠の形 合格の条件 対象 結果].each { |word| assert_includes result.stdout, word }
    end
  end
end
