require "minitest/autorun"
require_relative "../support/quiz_grade_sandbox"

describe "quiz_grade" do
  include QuizGradeSandbox

  it "正解なら、正解と答えと解説を1文ずつ見せる" do
    result = answer("last")

    assert_equal "✅ 正解\n→ last\n\n・last は最後を返す。\n・first は最初を返す。", shown_to_user(result)
  end

  it "選択肢の別の答えなら、不正解とあなたの回答を見せる" do
    result = answer("first")

    assert shown_to_user(result).start_with?("❌ 不正解（あなたの回答: first）\n→ last\n\n")
  end

  it "わからない、と答えたら、そう見せて正解と解説を続ける" do
    result = answer("わからない")

    assert shown_to_user(result).start_with?("🤔 わからない\n→ last\n\n")
  end

  it "選択肢に無い自由回答は、Claude に採点を任せる" do
    result = answer("最後の要素を返す")

    assert_equal "📝 自由回答なので Claude が採点します", shown_to_user(result)
  end

  it "採点したら、Claude に採点を繰り返さず次へ進むよう伝える" do
    result = answer("last")

    assert_includes result.json.dig("hookSpecificOutput", "additionalContext"), "採点を繰り返さず"
  end

  it "採点の鍵が無ければ何もしない" do
    result = answer("last", key: nil)

    assert_equal "", result.stdout
  end

  it "鍵が壊れていても会話を止めず、stderr に1行出す" do
    result = answer("last", key: "{")

    assert_equal 0, result.status
    assert_includes result.stderr, "quiz-grade:"
  end
end
