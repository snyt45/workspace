require "time"
require_relative "../lib/report_store"
require_relative "failed"
require_relative "stored_report"
require_relative "work_names"

module Talk
  class Inbox
    KEEP = 30
    JST = "+09:00"

    def initialize(space, store: ReportStore.new)
      @folder = store.folder(space)
      return if File.directory?(@folder)
      raise Failed, "space #{space} は報告の窓を使わない space です（置き場のフォルダがありません: #{@folder}）"
    end

    def work_names = names_of(reports)

    def answer(work, text)
      known = work_names
      found = known.find(work) or raise Failed, "作業「#{work}」はありません\n#{known.list}"
      of_work = reports.select { it.work_name && WorkNames.same?(it.work_name, found) }
      reply = { "text" => text, "at" => Time.now.getlocal(JST).iso8601 }
      written = of_work.filter_map { it.record(reply) }
      written.empty? ? refuse_nothing_to_answer(found, of_work) : written
    end

    def unanswered_work_names = names_of(reports.select(&:unanswered?))

    def newest_report = newest.path

    def write(report, page:, text:)
      written = create(report, page, text)
      remove_old(written.name)
      written.path
    end

    private

    def reports = report_names.map { stored(it) }
    def stored(name) = StoredReport.new(@folder, name)
    def names_of(reports) = WorkNames.new(reports.reverse.filter_map(&:work_name))

    def refuse_nothing_to_answer(work, of_work)
      last = of_work.reverse.flat_map { it.replies.reverse }.max_by { it["at"].to_s }
      told = last ? "最後の返事: #{last['text']}" : "返事もありません"
      raise Failed, "作業「#{work}」に、答えていない質問はありません。#{told}"
    end

    def newest
      reports.last or raise Failed, "space の置き場に報告がありません"
    end

    # 理由: 名前は秒までなので、同じ名前があれば次の秒まで待つ
    def create(report, page, text)
      loop do
        now = Time.now.getlocal(JST)
        written = StoredReport.written_at(@folder, now)
        return written if written.write(report.merge("at" => now.iso8601), page:, text:)
        sleep 0.1
      end
    rescue SystemCallError => e
      raise Failed, "報告を書けません: #{e.message.lines.first.to_s.strip}"
    end

    def remove_old(written)
      excess = report_names.size - KEEP
      return if excess <= 0
      reports.reject { it.name == written || it.unanswered? }.first(excess).each(&:remove)
    end

    def report_names = ReportStore.names(@folder)
  end
end
