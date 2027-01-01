require "time"
require_relative "../lib/report_store"
require_relative "../lib/failure"
require_relative "stored_report"
require_relative "work_names"

module Talk
  class Inbox
    KEEP = 30
    JST = "+09:00"

    Written = Data.define(:path, :notice)

    def initialize(space, store: ReportStore.new)
      @folder = store.folder(space)
      return if File.directory?(@folder)
      raise Failure, "space #{space} は報告の窓を使わない space です（置き場のフォルダがありません: #{@folder}）"
    end

    def work_names = WorkNames.new(reports.reverse.filter_map(&:work_name))

    def answer(work, text)
      known = work_names
      found = known.find(work) or raise Failure, "作業「#{work}」はありません\n#{known.list}"
      of_work = reports_of(found)
      reply = { "text" => text, "at" => Time.now.getlocal(JST).iso8601 }
      written = of_work.filter_map { it.record(reply) }
      written.empty? ? refuse_nothing_to_answer(found, of_work) : written
    end

    def unanswered_work_names = WorkNames.new(reports.select(&:unanswered?).reverse.filter_map(&:work_name))

    def newest_report = (reports.last or raise Failure, "space の置き場に報告がありません").path

    def reply_action(report)
      previous = reports_of(report["topic"]).last
      return :new unless previous && previous.title.to_s.strip == report["title"].to_s.strip
      return :new if previous.replies.any?
      previous.html? ? :skip : :replace
    end

    def write(report, page:, text:, replace: false)
      previous = replace ? replace_target(report) : nil
      written = create(report, page, text)
      notice = previous && remove_previous(previous)
      remove_old(written.name, keep: notice && previous.name)
      Written.new(path: written.path, notice:)
    end

    private

    def reports = report_names.map { stored(it) }
    def stored(name) = StoredReport.new(@folder, name)

    def reports_of(work) = reports.select { |it| it.work_name && WorkNames.same?(it.work_name, work) }

    def replace_target(report)
      work = report["topic"]
      previous = reports_of(work).last
      unless previous
        raise Failure, "作業「#{work}」の前の報告がありません。--replace は、同じ作業の前の報告を置き換えます\n#{work_names.list}"
      end
      raise Failure, "前の報告に返事があります。--replace を付けずに書いてください: #{previous.path}" if previous.replies.any?
      previous
    end

    def remove_previous(previous)
      if previous.replies.any?
        return "前の報告に返事が届いたので、前の報告を残しました: #{previous.path}"
      end
      previous.remove
      nil
    end

    def refuse_nothing_to_answer(work, of_work)
      last = of_work.reverse.flat_map { it.replies.reverse }.max_by { it["at"].to_s }
      told = last ? "最後の返事: #{last['text']}" : "返事もありません"
      raise Failure, "作業「#{work}」に、答えていない質問はありません。#{told}"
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
      raise Failure, "報告を書けません: #{e.message.lines.first.to_s.strip}"
    end

    def remove_old(written, keep: nil)
      excess = report_names.size - KEEP
      return if excess <= 0
      reports.reject { it.name == written || it.name == keep || it.unanswered? }.first(excess).each(&:remove)
    end

    def report_names = ReportStore.names(@folder)
  end
end
