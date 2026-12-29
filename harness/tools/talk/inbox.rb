require "fileutils"
require "json"
require "time"
require_relative "../lib/report_store"
require_relative "failed"

module Talk
  class Inbox
    KEEP = 30
    JST = "+09:00"

    def initialize(space, store: ReportStore.new)
      @folder = store.folder(space)
      return if File.directory?(@folder)
      raise Failed, "space #{space} は報告の窓を使わない space です（置き場のフォルダがありません: #{@folder}）"
    end

    def work_names
      report_names.reverse.filter_map { work_name(it) }.uniq
    end

    def unanswered_questions
      name = report_names.last or return []
      remaining_of(name).map { it.merge("from" => it["from"] || name.delete_suffix(".json")) }
    end

    def answer(text)
      name = newest_name
      raise Failed, "一番新しい報告に質問がありません: #{path(name)}" if questions_of(name).empty?
      reply = { "text" => text, "at" => Time.now.getlocal(JST).iso8601 }
      replies = replies_of(name)
      return create_replies(name, [reply]) if replies.empty? && !File.exist?(path(replies_name(name)))
      refuse_replied(replies) if remaining_of(name).empty?
      replace_replies(name, [*replies, reply])
    end

    def newest_report = path(newest_name)

    def write(report, page:, text:)
      file = create(report, page, text)
      remove_old
      file
    end

    private

    def work_name(name)
      fields = JSON.parse(File.read(path(name)))
      fields["topic"] || fields["title"]
    rescue Errno::ENOENT
      nil
    end

    def newest_name
      report_names.last or raise Failed, "space の置き場に報告がありません"
    end

    # 理由: File.link は同じ名前があると失敗するので、同時に書いても前の報告を上書きしない。名前は秒までなので、次の秒まで待つ
    def create(report, page, text)
      temporary = path(".#{Process.pid}.tmp")
      temporary_page = path(".#{Process.pid}.html")
      temporary_text = path(".#{Process.pid}.md")
      File.write(temporary_page, page)
      File.write(temporary_text, text)
      loop do
        now = Time.now.getlocal(JST)
        name = now.strftime("%Y%m%d-%H%M%S")
        File.write(temporary, JSON.pretty_generate(report.merge("at" => now.iso8601, "page" => beside("#{name}.json", "html"))))
        file = path("#{name}.json")
        return file if link_all(temporary_page => beside(file, "html"), temporary_text => beside(file, "md"), temporary => file)
        sleep 0.1
      end
    rescue SystemCallError => e
      raise Failed, "報告を書けません: #{e.message.lines.first.to_s.strip}"
    ensure
      FileUtils.rm_f([temporary, temporary_page, temporary_text])
    end

    def link_all(links)
      linked = []
      links.each do |source, target|
        File.link(source, target)
        linked << target
      end
    rescue SystemCallError => e
      FileUtils.rm_f(linked)
      raise unless e.is_a?(Errno::EEXIST)
      false
    end

    def remaining_of(name)
      replies = replies_of(name)
      return questions_of(name) if replies.empty?
      open = replies.last.fetch("open", [])
      questions_of(name).select.with_index(1) { |_, number| open.include?(number) }
    end

    def create_replies(name, replies)
      with_temporary(replies) do |temporary|
        file = path(replies_name(name))
        File.link(temporary, file)
        file
      end
    rescue Errno::EEXIST
      refuse_replied(replies_of(name))
    end

    def replace_replies(name, replies)
      with_temporary(replies) do |temporary|
        file = path(replies_name(name))
        File.rename(temporary, file)
        file
      end
    end

    def with_temporary(replies)
      temporary = path(".#{Process.pid}.tmp")
      File.write(temporary, JSON.pretty_generate(replies))
      yield temporary
    ensure
      FileUtils.rm_f(temporary)
    end

    def refuse_replied(replies)
      raise Failed, "一番新しい報告には、もう返事があります: #{replies.map { it["text"] }.join(" / ")}"
    end

    def questions_of(name) = JSON.parse(File.read(path(name))).fetch("questions", [])

    def replies_of(name)
      file = path(replies_name(name))
      File.exist?(file) ? JSON.parse(File.read(file)) : []
    end

    def remove_old
      report_names[...-KEEP]&.each do |name|
        FileUtils.rm_f([path(name), path(replies_name(name)), *%w[png html md].map { path(beside(name, it)) }])
      end
    end

    def report_names = ReportStore.names(@folder)
    def replies_name(name) = beside(name, "replies.json")
    def beside(name, extension) = ReportStore.beside(name, extension)
    def path(name) = File.join(@folder, name)
  end
end
