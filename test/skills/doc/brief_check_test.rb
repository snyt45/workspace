require "minitest/autorun"
require_relative "../../support/doc_check_sandbox"

describe "brief_check" do
  let(:sandbox) { DocCheckSandbox.new }
  after { sandbox.cleanup }
  quality = "このページ自体を、不要な情報を削ぎ落とし…の手本に。用語は初出で一言説明し、内輪の言葉を作らない\n"

  it "番号付きの行だけを問いとして数える（見出しと箇条の番号は数えない）" do
    text = "## 調べること\n1. 一つ目\n### 2. 見出しは数えない\n- 3. 箇条も数えない\n  2. 入れ子の番号は数える\n" + quality

    checks = sandbox.brief_check(text)

    assert_equal 2, checks["問いの数"].value
    assert_equal "一つ目 / 入れ子の番号は数える", checks["見立ての無い問い"].seen
  end

  it "括弧か「例」のある問いは見立てがあるとし、無い問いを見た物に出す" do
    checks = sandbox.brief_check("1. A は何か（B と C の境目）\n2. D の例: E\n3. F はどうか\n" + quality)

    assert_equal 1, checks["見立ての無い問い"].value
    assert_equal "F はどうか", checks["見立ての無い問い"].seen
  end

  it "品質の指示は2つとも要る" do
    checks = sandbox.brief_check("1. 問い（手がかり）\n不要な情報を削ぎ落とし、…\n")

    assert_equal 1, checks["品質の指示の欠け"].value
    assert_equal "用語は初出で一言説明", checks["品質の指示の欠け"].seen
  end

  it "手がかりのある問い5つと品質の指示があれば通り、0 で終わる" do
    checks = sandbox.brief_check((1..5).map { |i| "#{i}. 問い#{i}（手がかり）\n" }.join + quality)

    assert_empty sandbox.stopped(checks)
    assert_equal 0, sandbox.exit_code
  end

  it "問いが6つあると止まり、1 で終わる" do
    checks = sandbox.brief_check((1..6).map { |i| "#{i}. 問い#{i}（手がかり）\n" }.join + quality)

    assert_equal ["問いの数"], sandbox.stopped(checks)
    assert_equal 1, sandbox.exit_code
  end

  it "見立ての無い問いが1つでもあると止まる" do
    assert_equal ["見立ての無い問い"], sandbox.stopped(sandbox.brief_check("1. 問い（手がかり）\n2. 何と言えるか\n" + quality))
  end

  it "品質の指示が無いと止まる" do
    assert_equal ["品質の指示の欠け"], sandbox.stopped(sandbox.brief_check("1. 問い（手がかり）\n"))
  end

  it "ファイルを渡さないと、使い方を出して 1 で終わる" do
    result = sandbox.run_ruby(File.join(DocCheckSandbox::SCRIPTS, "brief_check.rb"))

    assert_equal "brief_check: usage: brief_check.rb <brief.md>\n", result.stderr
    assert_equal 1, result.exit_code
  end

  describe "ユーザーが評価した依頼文（例のフォルダがあるときだけ）" do
    expect_ng = {
      "gold" => [],
      "run1" => [],
      "no-material" => [],
      "no-quality" => ["品質の指示の欠け"],
      "template" => ["見立ての無い問い"],
      "bloated" => ["問いの数", "見立ての無い問い"].sort,
    }

    before do
      missing = sandbox.examples_missing_message("briefs")
      skip missing if missing
    end

    it "どの依頼文も、決めた検査でだけ止まる（よい2つは止まらない）" do
      expect_ng.each do |name, expected|
        assert_equal expected, sandbox.stopped(sandbox.brief_check(sandbox.example("briefs", "#{name}.md"))), name
      end
    end

    it "どの検査も、悪い依頼文を1つは止める" do
      checks = sandbox.brief_check(sandbox.example("briefs", "gold.md"))

      checks.keys.each { |check| assert expect_ng.values.flatten.include?(check), check }
    end

    it "上限は gold の実測" do
      checks = sandbox.brief_check(sandbox.example("briefs", "gold.md"))

      assert_equal sandbox.limits(checks), sandbox.measured(checks)
    end
  end
end
