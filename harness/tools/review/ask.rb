require_relative "../lib/ask_ai"

module Review
  def self.ask(prompt, repo:, tools:, schema:, on_spending: nil)
    AskAi.call(prompt, command: ENV["REVIEW_AI"], seconds: Float(ENV.fetch("REVIEW_AI_TIMEOUT_SECONDS", AskAi::DEFAULT_SECONDS)), dir: repo.dir, tools:, schema:, on_spending:)
  end

  def self.list_in(answer, key)
    list = answer[key]
    return list if list.is_a?(Array) && list.all? { it.is_a?(Hash) && (!block_given? || yield(it)) }
    raise AskAi::Error, "no #{key} array in the AI output: #{answer.to_json[0, 200]}"
  end
end
