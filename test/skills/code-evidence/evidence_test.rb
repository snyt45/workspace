require "minitest/autorun"
require_relative "../../support/evidence_sandbox"

describe "evidence.rb" do
  let(:sandbox) { EvidenceSandbox.new }
  after { sandbox.cleanup }

  it "根拠が指定コミットのコードと合えば、NG 0 の集計を出して 0 で終わる" do
    sandbox.write_evidence(sandbox.fact("F1", "期限は今と比べて判定する", evidence: [sandbox.evidence_of_expired]))

    result = sandbox.check

    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "事実 1 / NG 0 / 確認が要る 1 / 未確認 0"
  end

  it "抜き出し・行・ファイル・label が合わない根拠を NG に並べ、1 で終わる" do
    wrong = [sandbox.evidence_of_expired(snippet: ["created_at"]), sandbox.evidence_of_expired(lines: "9"),
             sandbox.evidence_of_expired.merge("path" => "missing.rb"), sandbox.evidence_of_expired.merge("label" => "")]
    sandbox.write_evidence(sandbox.fact("F1", "期限で判定する", evidence: wrong))

    result = sandbox.check

    assert_equal 1, result.exit_code
    ["F1: 抜き出し「created_at」が api:coupon.rb:2-4 に無い", "F1: 行が範囲外 api:coupon.rb:9（5 行）",
     "F1: ファイルが無い api:missing.rb:2-4", "F1: api:coupon.rb:2-4 に label が無い"].each { |line| assert_includes result.stdout, line }
  end

  it "検索のヒットの数が count と違うときと、notes のキーがヒットに無いときは NG" do
    search = sandbox.search_for("expires_at", count: 2, notes: { "api:coupon.rb:3" => "判定そのもの", "api:coupon.rb:9" => "古い" })
    sandbox.write_evidence(sandbox.fact("F1", "expires_at を読むのは判定だけ", searches: [search]))

    result = sandbox.check

    assert_includes result.stdout, "F1: 検索「expires_at」は count 2 と書いたが、いまは 1 件"
    assert_includes result.stdout, "F1: 検索「expires_at」の notes の api:coupon.rb:9 がヒットに無い"
    refute_includes result.stdout, "api:coupon.rb:3 がヒットに無い"
  end

  it "repos のコミットが無いときは、それだけを NG にする" do
    sandbox.write_evidence(sandbox.fact("F1", "期限で判定する", evidence: [sandbox.evidence_of_expired]), commit: "0" * 40)

    result = sandbox.check

    assert_equal 1, result.exit_code
    assert_includes result.stdout, "- repos.api: コミット #{'0' * 40} が無い"
  end

  it "--record で確認の結果とハッシュを書き込み、そのあと --strict が通る" do
    sandbox.write_evidence(sandbox.fact("F1", "期限は今と比べて判定する", evidence: [sandbox.evidence_of_expired]))
    assert_equal 1, sandbox.check("--strict").exit_code

    result = sandbox.record("F1" => { "verdict" => "支持", "reason" => "判定の行がある" })

    assert_includes result.stdout, "1 件の確認を書き込んだ"
    assert_equal ["支持", "判定の行がある"], sandbox.fact_in_file("F1").values_at("verdict", "verdict_reason")
    assert_equal 0, sandbox.check("--strict").exit_code
  end

  it "確認の後に中身が変わった事実は、確認がまだに戻り、--strict で NG になる" do
    sandbox.write_evidence(sandbox.fact("F1", "期限は今と比べて判定する", evidence: [sandbox.evidence_of_expired]))
    sandbox.record("F1" => { "verdict" => "支持", "reason" => "ok" })
    sandbox.change_claim("F1", "期限は明日と比べて判定する")

    result = sandbox.check("--strict")

    assert_includes result.stdout, "- F1 [確認の後に変わった] 期限は明日と比べて判定する"
    assert_includes result.stdout, "F1: 確認の後に中身が変わった（新しい確認の AI に読ませて --record する）"
  end

  it "無いことの主張で検索が無い事実は注意として出し、NG にはしない" do
    sandbox.write_evidence(sandbox.fact("F1", "期限は今としか比べない", evidence: [sandbox.evidence_of_expired]))

    result = sandbox.check

    assert_equal 0, result.exit_code
    assert_includes result.stdout, "## 無いことの主張で、検索が無い（読んだ範囲で確認）\n- F1 期限は今としか比べない"
  end

  it "根拠が1つも無い事実は未確認として数え、資料のみ はコードの根拠がある事実に付けられない" do
    sandbox.write_evidence(sandbox.fact("F1", "まだ調べていない"),
                           sandbox.fact("F2", "期限で判定する", evidence: [sandbox.evidence_of_expired], verdict: "資料のみ"))

    result = sandbox.check

    assert_includes result.stdout, "## 未確認\n- F1 まだ調べていない"
    assert_includes result.stdout, "F2: コードの根拠があるのに verdict が 資料のみ"
  end

  it "--record の結果に知らない事実があれば、道具の名前つきの文で 1 で終わる" do
    sandbox.write_evidence(sandbox.fact("F1", "期限で判定する", evidence: [sandbox.evidence_of_expired]))

    result = sandbox.record("F9" => { "verdict" => "支持" })

    assert_equal [1, "evidence.rb: F9 is not in evidence.json\n"], [result.exit_code, result.stderr]
  end

  it "--help で使い方を出し、引数の誤りは道具の名前つきの文で 1 で終わる" do
    assert_includes sandbox.run_ruby(EvidenceSandbox::EVIDENCE, "--help").stdout, "evidence.rb FILE --strict"

    result = sandbox.run_ruby(EvidenceSandbox::EVIDENCE)

    assert_equal [1, "evidence.rb: usage: evidence.rb FILE [--strict] [--record RESULT]\n"], [result.exit_code, result.stderr]
  end
end
