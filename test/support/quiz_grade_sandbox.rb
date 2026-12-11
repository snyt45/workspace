require "json"
require_relative "sandbox"

class QuizGradeSandbox < Sandbox
  HOOK = File.join(DOTFILES, "claude/.claude/hooks/quiz_grade/quiz_grade.rb")
  QUESTION = "Ruby の配列の最後の要素は？".freeze
  OPTIONS = [{ "label" => "last" }, { "label" => "first" }, { "label" => "わからない" }].freeze

  def key(answer:, why:)
    { QUESTION => { "answer" => answer, "why" => why } }
  end

  def answer(answer, key: nil, source: nil)
    metadata = { "source" => source || (key && "quiz:#{key.to_json}") }.reject { |_, value| value.nil? }
    input = {
      "tool_input" => { "questions" => [{ "question" => QUESTION, "options" => OPTIONS }], "metadata" => metadata },
      "tool_response" => { "answers" => { QUESTION => answer } }
    }
    run_ruby(HOOK, input: input.to_json)
  end

  def shown_to_user(result)
    result.json["systemMessage"]
  end
end
