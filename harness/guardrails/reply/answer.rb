require_relative "../lib/result"

module Reply
  class Answer
    EVIDENCE_REQUEST = "実行したコマンドと、その出力の一部を `コマンド` → `出力の一部` の形で同じ行に付けるか、確かめていないと書き直す。"
    REPORT_REQUEST = "この space は報告の窓を使う。報告と質問は先に talk で出し、返事には、窓に書いた報告の全文を貼るか、ページをアーティファクトに上げてその URL・報告の題・結論・質問と答えを書く。窓からの返事への短い答えなら、このまま終えてよい。"
    REWRITE_NOTE = "直した返事は、最初に「（guardrails/reply の指摘で直す）」と1行書いてから。"
    HEADLINE = "No evidence for lines that say you checked:"
    REPORT_HEADLINE = "Reports and questions to the user go through talk first:"

    def initialize(verdicts:, elapsed_ms:, stop_hook_active:, report: nil)
      @verdicts = verdicts
      @elapsed_ms = elapsed_ms
      @stop_hook_active = stop_hook_active
      @report = report
    end

    def call
      return passed if failed.empty? && @report.nil?

      rejected
    end

    private

    def failed = @failed ||= @verdicts.reject(&:ok?)

    def passed
      return Guardrails::Result.none if @verdicts.empty?

      Guardrails::Result.notify(format("check %d/%d (%.0fms) ✓", @verdicts.size, @verdicts.size, @elapsed_ms))
    end

    def rejected
      summary = format("check %d/%d (%.0fms) ✗", @verdicts.size - failed.size, total_count, @elapsed_ms)
      return Guardrails::Result.notify("#{summary}\n#{details}") if @stop_hook_active

      Guardrails::Result.block(summary, "#{details}\n#{request}")
    end

    def total_count = @verdicts.size + (@report ? 1 : 0)

    def details
      sections = []
      sections << [HEADLINE, *failed.map { "- #{it.result}: #{it.line}" }].join("\n") unless failed.empty?
      sections << [REPORT_HEADLINE, *@report.reasons.map { "- #{it}" }].join("\n") if @report
      sections.join("\n")
    end

    def request
      parts = []
      parts << EVIDENCE_REQUEST << REWRITE_NOTE unless failed.empty?
      parts << REPORT_REQUEST if @report
      parts.join("\n")
    end
  end
end
