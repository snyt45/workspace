require_relative "../lib/result"

module Reply
  class Answer
    REPORT_REQUEST = "この space は報告の窓を使う。報告は返事に「# 題」と、次の行に「作業: 名前」か「新しい作業: 名前」を書き、本文と質問を続けて1回だけ書く。返事が終わると、その部分が報告の窓に写る。HTML の報告だけは先に talk --html で書き、talk が作った .md の全文を返事に書く。ほかの決まりは lead の report.md の「リードが報告と質問を届ける所」に従う。窓からの返事への短い答えなら、このまま終えてよい。"
    REPORT_HEADLINE = "Reports and questions to the user go in the reply in report form:"

    def initialize(report:, stop_hook_active:)
      @report = report
      @stop_hook_active = stop_hook_active
    end

    def call
      return Guardrails::Result.none unless @report

      rejected
    end

    private

    def rejected
      summary = "check 0/1 ✗"
      return Guardrails::Result.notify("#{summary}\n#{details}") if @stop_hook_active

      Guardrails::Result.block(summary, "#{details}\n#{REPORT_REQUEST}")
    end

    def details = [REPORT_HEADLINE, *@report.reasons.map { "- #{it}" }].join("\n")
  end
end
