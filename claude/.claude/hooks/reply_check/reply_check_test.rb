require "minitest/autorun"
require_relative "../support/reply_check_sandbox"

describe "reply_check" do
  GOOD = "確かめました（`mise run check:wt` → `ok wt 5/5`）。".freeze
  BAD = "確かめました（`mise run check:wt` → `ok wt 9/9`）。".freeze
  REWRITE_REQUEST = "\n実行したコマンドと、その出力の一部を `コマンド` → `出力の一部` の形で同じ行に付けるか、確かめていないと書き直す。" \
                    "\n直した返事は、最初に「（hook reply_check の指摘で直す）」と1行書いてから。".freeze

  before do
    @s = ReplyCheckSandbox.new
    @s.records(@s.user_says("wt のテストを回して"), *@s.bash_run("toolu_A", "mise run check:wt", "[check:wt] ok wt 5/5\n"))
  end
  after { @s.remove }

  describe "主張の行の見つけ方" do
    it "確かめた・確認したの形は、根拠が無ければどれも止まる" do
      ["wt のテストを確かめました。", "テストも確認しました。", "動作は確認済み。",
       "確かめた。", "確認した、動いている。", "確かめたところ、動いていました。"].each do |reply|
        verdicts = @s.verdicts(reply)

        assert_equal "0/1", verdicts.score, reply
        assert_equal [["根拠なし", reply]], verdicts.failures, reply
      end
    end

    it "「確かめたこと」のように名詞になる形は、主張として見ない" do
      table = "| 返答の形 | 決まった順（結論 → 決めてほしいこと → 確かめたこと → 確認したこと → 用語） |"
      [table, "- 「確かめたこと」の節に、実行した結果を書く", "確かめたコマンドも出力もないので、確かめていません。",
       "私がどう確かめたかの細部は省きます。", "確かめたことを書いた。"].each do |reply|
        result = @s.reply_check(reply)

        assert_nil result.json, reply
      end
    end

    it "「」の中だけにある語は、主張として見ない" do
      ["「確かめた」と言ってよいのは、検査が ok を返したときだけ。", "「確かめた、と書いた行」は対象です。",
       "「確かめました。」と書きます。", "「確認済み」の欄を見る。", "「確かめた、」と「確認した。」の違い"].each do |reply|
        result = @s.reply_check(reply)

        assert_nil result.json, reply
      end
    end

    it "同じ行の「」の外にある語は、主張として見る" do
      quoted_ok = "「結論」を確かめました（`mise run check:wt` → `ok wt 5/5`）。"

      assert_equal [["根拠なし", "「結論」の節で確かめました。"]], @s.verdicts("「結論」の節で確かめました。").failures
      assert_equal [["根拠なし", "「確かめた、は…」と書いて、確かめました。"]], @s.verdicts("「確かめた、は…」と書いて、確かめました。").failures
      assert_equal ReplyCheckSandbox::Verdicts.new("1/1", []), @s.verdicts(quoted_ok)
    end

    it "「」を除いた後ろに句読点が無くても、主張の語は残る" do
      verdicts = @s.verdicts("確かめた「結果」。")

      assert_equal [["根拠なし", "確かめた「結果」。"]], verdicts.failures
    end

    it "字下げしたコードの囲みの中は見ない" do
      result = @s.reply_check("  ```\n確かめました\n  ```\n")

      assert_nil result.json
    end
  end

  describe "根拠の照合" do
    it "2行以上の返答は、主張の行ごとに判定する" do
      reply = "wt のテストを確かめました（`mise run check:wt` → `ok wt 5/5`）。\n入口は4つです。\nlint も確認しました。\n"

      verdicts = @s.verdicts(reply)

      assert_equal "1/2", verdicts.score
      assert_equal [["根拠なし", "lint も確認しました。"]], verdicts.failures
    end

    it "根拠の無い行の次の行も判定する" do
      verdicts = @s.verdicts("確かめました。\nlint も確認しました。")

      assert_equal "0/2", verdicts.score
      assert_equal [["根拠なし", "確かめました。"], ["根拠なし", "lint も確認しました。"]], verdicts.failures
    end

    it "コマンドと出力は、同じ1回の実行から取る" do
      @s.records(*@s.bash_run("A", "mise run check:a", "ok a 1/1"), *@s.bash_run("B", "mise run check:b", "ok b 2/2"))

      same = @s.verdicts("確かめました（`mise run check:b` → `ok b 2/2`）。")
      crossed = @s.verdicts("確かめました（`mise run check:a` → `ok b 2/2`）。")
      both = @s.verdicts("確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok b 2/2`）。")
      half = @s.verdicts("確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok a 1/1`）。")

      assert_equal ["1/1", "0/1", "1/1", "0/1"], [same, crossed, both, half].map(&:score)
      assert_equal "照合できない", half.failures.first.first
    end

    it "根拠になるのは Bash の実行だけで、出力の文字の部分は空白を除いてつなげる" do
      text_pieces = [{ "type" => "text", "text" => "ok  n\n 4/4" }, "文字列", { "type" => "text" }, { "type" => "text", "text" => "!" }]
      @s.records(@s.tool_use("R", "Read", { "command" => "mise run check:r" }), @s.tool_result("R", "ok r 3/3"),
                 *@s.bash_run("N", "ignored", text_pieces),
                 { "type" => "user", "message" => { "content" => nil } }, { "type" => "user", "message" => nil },
                 { "type" => "system" }, @s.user_says("文字列だけの発話"))

      assert_equal "1/1", @s.verdicts("確かめました（`ignored` → `okn4/4!`）。").score
      assert_equal [["照合できない", "確かめました（`mise run check:r` → `ok r 3/3`）。"]],
                   @s.verdicts("確かめました（`mise run check:r` → `ok r 3/3`）。").failures
    end

    it "コマンドの無い Bash の実行は、どのコマンドの引用とも合わない" do
      @s.records(@s.tool_use("E", "Bash", {}), @s.tool_result("E", "ok e"))

      result = @s.reply_check("確かめました（`X` → `ok e`）。")

      assert_equal 0, result.status
      assert_includes result.json["reason"], "- 照合できない: 確かめました（`X` → `ok e`）。"
    end

    it "結果の中身が null の実行は出力が空になり、後ろの正しい記録も落とさない" do
      odd = { "type" => "assistant", "message" => { "content" => ["文字列の要素", { "type" => "tool_use", "id" => "N", "name" => "Bash", "input" => { "command" => "ls" } }] } }
      @s.records(odd, @s.tool_result("N", nil), *@s.bash_run("M", "mise run check:wt", "ok wt 5/5"))

      assert_equal "0/1", @s.verdicts("確かめました（`ls` → `x`）。").score
      assert_equal "1/1", @s.verdicts("確かめました（`ls` → ` `）。").score
      assert_equal "1/1", @s.verdicts(GOOD).score
    end
  end

  describe "出力" do
    it "主張の行が無ければ、何も出さずに終わる" do
      [@s.reply_check("入口は4つです。"), @s.reply_check(nil), @s.run("transcript_path" => @s.transcript_path)].each do |result|
        assert_equal 0, result.status
        assert_equal "", result.stdout
      end
    end

    it "全部通れば、件数と時間と ✓ を画面に1行だけ出す" do
      result = @s.reply_check(GOOD)

      assert_equal 0, result.status
      assert_match(/\A【hook reply_check】check 1\/1 \(\d+ms\) ✓\z/, result.json["systemMessage"])
      assert_equal({ "systemMessage" => "【hook reply_check】check 1/1 (NNms) ✓" }, @s.json_without_time(result))
    end

    it "通らない行があれば、止めて、その行と理由と書き直し方をモデルに返す" do
      result = @s.reply_check(BAD)

      expected = { "systemMessage" => "【hook reply_check】check 0/1 (NNms) ✗", "decision" => "block",
                   "reason" => "【hook reply_check】No evidence for lines that say you checked:\n- 照合できない: #{BAD}#{REWRITE_REQUEST}" }
      assert_equal 0, result.status
      assert_equal expected, @s.json_without_time(result)
    end

    it "続けて2回目は止めず、通らない行を画面にだけ出す" do
      result = @s.reply_check(BAD, stop_hook_active: true)

      assert_equal({ "systemMessage" => "【hook reply_check】check 0/1 (NNms) ✗\n- 照合できない: #{BAD}" }, @s.json_without_time(result))
    end

    it "通った数と全体の数を出し、通らない行だけを前後の空白を除いて並べる" do
      result = @s.reply_check("  #{GOOD}\n#{BAD}\n確認しました。")

      json = @s.json_without_time(result)
      assert_equal "【hook reply_check】check 1/3 (NNms) ✗", json["systemMessage"]
      assert_includes json["reason"], "- 照合できない: #{BAD}\n- 根拠なし: 確認しました。"
      refute_includes json["reason"], GOOD
    end

    it "日本語は \\u に直さず、改行で終わる1行の JSON で出す" do
      [@s.reply_check(GOOD), @s.reply_check(BAD), @s.reply_check(BAD, stop_hook_active: true)].each do |result|
        assert_includes result.stdout, "check"
        refute_includes result.stdout, "\\u"
        assert_equal 1, result.stdout.count("\n")
      end
    end

    it "--help で、根拠の形・合格の条件・対象・結果を出す" do
      result = @s.run_with_args("--help")

      assert_equal 0, result.status
      %w[根拠の形 合格の条件 対象 結果].each { |word| assert_includes result.stdout, word }
    end
  end
end
