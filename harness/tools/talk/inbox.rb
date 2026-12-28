require "fileutils"
require "json"
require "time"
require_relative "failed"

module Talk
  class Inbox
    KEEP = 30
    REPORT_FILE = /\A\d{8}-\d{6}\.json\z/
    JST = "+09:00"
    DEFAULT_ROOT = "~/.local/state/herdr-app/talk"

    def initialize(space, root: ENV.fetch("TALK_ROOT") { File.expand_path(DEFAULT_ROOT) })
      @folder = File.join(root, space)
      return if File.directory?(@folder)
      raise Failed, "space #{space} は報告の窓を使わない space です（置き場のフォルダがありません: #{@folder}）"
    end

    def unanswered_questions
      name = report_names.last or return []
      return [] unless replies_of(name).empty?
      questions_of(name).map { it.merge("from" => it["from"] || name.delete_suffix(".json")) }
    end

    def answer(text)
      name = report_names.last
      raise Failed, "space の置き場に報告がありません" unless name
      raise Failed, "一番新しい報告に質問がありません: #{path(name)}" if questions_of(name).empty?
      create_replies(name, [{ "text" => text, "at" => Time.now.getlocal(JST).iso8601 }])
    end

    def with_temporary_image
      image = path(".#{Process.pid}.png")
      yield image
    ensure
      FileUtils.rm_f(image)
    end

    def write(report, page:, image: nil)
      file = create(report, page, image)
      remove_old
      file
    end

    private

    # 理由: File.link は同じ名前があると失敗するので、同時に書いても前の報告を上書きしない。名前は秒までなので、次の秒まで待つ
    def create(report, page, image)
      temporary = path(".#{Process.pid}.tmp")
      temporary_page = path(".#{Process.pid}.html")
      File.write(temporary_page, page)
      loop do
        now = Time.now.getlocal(JST)
        name = now.strftime("%Y%m%d-%H%M%S")
        picture = image && { "file" => "#{name}.png", **image.fetch(:size) }
        File.write(temporary, JSON.pretty_generate(report.merge("at" => now.iso8601, "image" => picture, "page" => "#{name}.html")))
        file = path("#{name}.json")
        links = { temporary_page => path("#{name}.html") }
        links[image.fetch(:file)] = path("#{name}.png") if image
        links[temporary] = file
        return file if link_all(links)
        sleep 0.1
      end
    ensure
      FileUtils.rm_f([temporary, temporary_page])
    end

    def link_all(links)
      linked = []
      links.each do |source, target|
        File.link(source, target)
        linked << target
      end
    rescue Errno::EEXIST
      FileUtils.rm_f(linked)
      false
    end

    def create_replies(name, replies)
      temporary = path(".#{Process.pid}.tmp")
      File.write(temporary, JSON.pretty_generate(replies))
      file = path(replies_name(name))
      File.link(temporary, file)
      file
    rescue Errno::EEXIST
      raise Failed, "一番新しい報告には、もう返事があります: #{replies_of(name).map { it["text"] }.join(" / ")}"
    ensure
      FileUtils.rm_f(temporary)
    end

    def questions_of(name) = JSON.parse(File.read(path(name))).fetch("questions", [])

    def replies_of(name)
      file = path(replies_name(name))
      File.exist?(file) ? JSON.parse(File.read(file)) : []
    end

    def remove_old
      report_names[...-KEEP]&.each do |name|
        FileUtils.rm_f([path(name), path(replies_name(name)), path(name.sub(/\.json\z/, ".png")), path(name.sub(/\.json\z/, ".html"))])
      end
    end

    def report_names = Dir.children(@folder).grep(REPORT_FILE).sort
    def replies_name(name) = name.sub(/\.json\z/, ".replies.json")
    def path(name) = File.join(@folder, name)
  end
end
