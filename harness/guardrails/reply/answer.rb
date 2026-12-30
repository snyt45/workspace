require_relative "../lib/result"

module Reply
  class Answer
    REPORT_REQUEST = "この space は報告の窓を使う。報告と質問は先に talk で出し、返事には同じ確認1枚の全文を、開閉の中身を除いて貼る。ほかの報告の返事の形は lead の report.md の「リードが報告と質問を届ける所」に従う。窓からの返事への短い答えなら、このまま終えてよい。"
    REPORT_HEADLINE = "Reports and questions to the user go through talk first:"

    def initialize(report:, elapsed_ms:, stop_hook_active:)
      @report = report
      @elapsed_ms = elapsed_ms
      @stop_hook_active = stop_hook_active
    end

    def call
      return Guardrails::Result.none unless @report

      rejected
    end

    private

    def rejected
      summary = format("check 0/1 (%.0fms) ✗", @elapsed_ms)
      return Guardrails::Result.notify("#{summary}\n#{details}") if @stop_hook_active

      Guardrails::Result.block(summary, "#{details}\n#{REPORT_REQUEST}")
    end

    def details = [REPORT_HEADLINE, *@report.reasons.map { "- #{it}" }].join("\n")
  end
end
