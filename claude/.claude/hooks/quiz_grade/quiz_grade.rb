#!/opt/homebrew/opt/ruby/bin/ruby
require "json"

USAGE = <<~TEXT
  quiz_grade - Claude Code の PostToolUse hook（AskUserQuestion）。quiz を、回答した瞬間に採点してユーザーに見せる。
  Claude の応答を待たずに、正誤と解説を systemMessage で出す。

  採点の鍵は tool_input.metadata.source に quiz: と JSON で入れる（metadata はユーザーに表示されない）:
    quiz:{"<question>": {"answer": "<正解の label>", "why": "<解説>"}, ...}
  鍵の無い問いは何もしない。選択肢に無い自由回答は Claude に採点を任せる。
TEXT

KEY_PREFIX = "quiz:".freeze
UNSURE = "わからない".freeze
NEXT_STEP = "quiz は hook が採点し、正誤と解説をユーザーに表示済み。採点を繰り返さず、" \
            "誤答から見える誤解の深掘りと次の問い・説明に進む。自由回答だけは Claude が採点する。".freeze

def main
  return puts(USAGE) if ["-h", "--help"].include?(ARGV.first)
  hook = JSON.parse(STDIN.read)
  tool_input = hook.fetch("tool_input", {})
  keys = answer_keys(tool_input)
  return if keys.empty?
  answers = (hook["tool_response"] || {}).fetch("answers", {})
  print_for_user_and_claude(grades(tool_input, answers, keys).join("\n\n"))
end

def answer_keys(tool_input)
  source = (tool_input["metadata"] || {}).fetch("source", "")
  source.start_with?(KEY_PREFIX) ? JSON.parse(source.delete_prefix(KEY_PREFIX)) : {}
end

def grades(tool_input, answers, keys)
  questions = tool_input.fetch("questions", []).select { |question| keys.key?(question["question"]) }
  questions.map { |question| Grade.new(question, answers.fetch(question["question"], ""), keys[question["question"]]).to_s }
end

class Grade
  def initialize(question, answer, key)
    @labels = question.fetch("options", []).map { |option| option["label"] }
    @answer = answer
    @correct = key.fetch("answer")
    @why = key.fetch("why")
  end

  # 例: "✅ 正解\n→ B\n\n・A は古い。\n・B は新しい。"
  def to_s
    return "📝 自由回答なので Claude が採点します" if free_answer?
    "#{verdict}\n→ #{@correct}\n\n#{reasons}"
  end

  private

  def free_answer?
    ![@correct, UNSURE, *@labels].include?(@answer)
  end

  def verdict
    return "✅ 正解" if @answer == @correct
    return "🤔 わからない" if @answer == UNSURE
    "❌ 不正解（あなたの回答: #{@answer}）"
  end

  def reasons
    @why.split("。").reject { |sentence| sentence.strip.empty? }.map { |sentence| "・#{sentence}。" }.join("\n")
  end
end

def print_for_user_and_claude(message)
  puts JSON.generate(
    "systemMessage" => message,
    "hookSpecificOutput" => { "hookEventName" => "PostToolUse", "additionalContext" => NEXT_STEP }
  )
end

begin
  main
rescue StandardError => e
  warn "quiz_grade: #{e.message}"
  exit 1
end
