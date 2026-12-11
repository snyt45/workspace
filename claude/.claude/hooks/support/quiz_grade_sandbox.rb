require "json"
require_relative "hook_runner"

module QuizGradeSandbox
  HOOK = File.expand_path("../quiz_grade/quiz_grade.rb", __dir__)
  QUESTION = "Ruby の配列の最後の要素は？".freeze
  OPTIONS = [{ "label" => "last" }, { "label" => "first" }, { "label" => "わからない" }].freeze
  KEY = { QUESTION => { "answer" => "last", "why" => "last は最後を返す。first は最初を返す" } }.freeze

  module_function

  def answer(answer, key: KEY)
    metadata = key ? { "source" => "quiz:#{key.to_json}" } : {}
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
