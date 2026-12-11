require "json"
require_relative "hook_runner"

module QuizGradeSandbox
  HOOK = File.expand_path("../quiz_grade/quiz_grade.rb", __dir__)
  QUESTION = "Ruby の配列の最後の要素は？".freeze
  OPTIONS = [{ "label" => "last" }, { "label" => "first" }, { "label" => "わからない" }].freeze

  module_function

  def key(answer:, why:)
    { QUESTION => { "answer" => answer, "why" => why } }
  end

  def answer(answer, key: nil, source: nil)
    metadata = { "source" => source || (key && "quiz:#{key.to_json}") }.reject { |_, value| value.nil? }
    input = {
      "tool_input" => { "questions" => [{ "question" => QUESTION, "options" => OPTIONS }], "metadata" => metadata },
      "tool_response" => { "answers" => { QUESTION => answer } }
    }
    HookRunner.run(HOOK, input)
  end

  def shown_to_user(result)
    result.json["systemMessage"]
  end
end
