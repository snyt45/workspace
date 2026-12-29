require "json"
require "time"
require_relative "../lib/report_store"
require_relative "history"

module AgentFiles
  ReportEntry = Data.define(:time, :from, :title, :path, :source) do
    def kind = "report"
  end

  class Reports
    def initialize(store = ReportStore.new)
      @store = store
    end

    def entries = @store.reports.filter_map { |space, report| entry(space, report) }

    private

    def entry(space, report)
      page = ReportStore.beside(report, "html")
      return unless File.file?(page)
      fields = JSON.parse(File.read(report))
      return unless fields.is_a?(Hash)
      time = Time.iso8601(fields.fetch("at")).getlocal.strftime(TIME_FORMAT)
      ReportEntry.new(time, space, fields.fetch("title").to_s.gsub(/[\t\r\n]+/, " "), page, ReportStore.beside(report, "md"))
    # 理由: 1件が壊れていても、ほかの行は並べる。読めない・JSON でない・項目が無いか型や文字コードが違う、の例外だけを飛ばす
    rescue SystemCallError, JSON::ParserError, KeyError, TypeError, ArgumentError
      nil
    end
  end
end
