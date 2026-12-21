require "json"

class QuizSource
  KEY_PREFIX = "quiz:"
  UNSURE = "わからない"

  def initialize(tool_input)
    @text = ((tool_input["metadata"] || {})["source"]).to_s
  end

  def quiz? = @text.start_with?(KEY_PREFIX)

  def keys = JSON.parse(@text.delete_prefix(KEY_PREFIX))
end
