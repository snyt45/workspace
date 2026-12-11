require "minitest/autorun"
require_relative "../support/quiz_grade_sandbox"

describe "quiz_grade" do
  let(:sandbox) { QuizGradeSandbox.new }
  after { sandbox.cleanup }

  before { @key = sandbox.key(answer: "last", why: "last は最後を返す。first は最初を返す") }

  it "正解なら、正解と答えと、解説を1文ずつ見せる" do
    result = sandbox.answer("last", key: @key)

    assert_equal "✅ 正解\n→ last\n\n・last は最後を返す。\n・first は最初を返す。", sandbox.shown_to_user(result)
  end

  it "選択肢の別の答えなら、不正解とあなたの回答を見せる" do
    result = sandbox.answer("first", key: @key)

    assert sandbox.shown_to_user(result).start_with?("❌ 不正解（あなたの回答: first）\n→ last\n\n")
  end

  it "わからない、と答えたら、そう見せて正解と解説を続ける" do
    result = sandbox.answer("わからない", key: @key)

    assert sandbox.shown_to_user(result).start_with?("🤔 わからない\n→ last\n\n")
  end

  it "選択肢に無い自由回答は、Claude に採点を任せる" do
    result = sandbox.answer("最後の要素を返す", key: @key)

    assert_equal "📝 自由回答なので Claude が採点します", sandbox.shown_to_user(result)
  end

  it "採点したら、Claude に採点を繰り返さず次へ進むよう伝える" do
    result = sandbox.answer("last", key: @key)

    assert_includes result.json.dig("hookSpecificOutput", "additionalContext"), "採点を繰り返さず"
  end

  it "採点の鍵が無ければ何もしない" do
    result = sandbox.answer("last")

    assert_equal "", result.stdout
  end

  it "鍵の JSON が壊れていたら、stderr に1行出して exit 1（Claude Code は止めない）" do
    result = sandbox.answer("last", source: "quiz:{")

    assert_equal 1, result.exit_code
    assert_equal "", result.stdout
    assert_includes result.stderr, "quiz-grade:"
  end
end
