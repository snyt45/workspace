require_relative "../lib/result"

module Reply
  class Answer
    EVIDENCE_REQUEST = "実行したコマンドと、その出力の一部を `コマンド` → `出力の一部` の形で同じ行に付けるか、確かめていないと書き直す。"
    REWRITE_NOTE = "直した返事は、最初に「（guardrails/reply の指摘で直す）」と1行書いてから。"
    HEADLINE = "No evidence for lines that say you checked:"

    def initialize(verdicts:, elapsed_ms:, stop_hook_active:)
      @verdicts = verdicts
      @elapsed_ms = elapsed_ms
      @stop_hook_active = stop_hook_active
    end

    def call
      return passed if failed.empty?

      rejected
    end

    private

    def failed = @failed ||= @verdicts.reject(&:ok?)

    def passed
      return Guardrails::Result.none if @verdicts.empty?

      Guardrails::Result.notify(format("check %d/%d (%.0fms) ✓", @verdicts.size, @verdicts.size, @elapsed_ms))
    end

    def rejected
      summary = format("check %d/%d (%.0fms) ✗", @verdicts.size - failed.size, @verdicts.size, @elapsed_ms)
      details = failed.map { "- #{it.result}: #{it.line}" }.join("\n")
      request = [EVIDENCE_REQUEST, REWRITE_NOTE].join("\n")
      return Guardrails::Result.notify("#{summary}\n#{details}") if @stop_hook_active

      Guardrails::Result.block(summary, "#{HEADLINE}\n#{details}\n#{request}")
    end
  end
end
