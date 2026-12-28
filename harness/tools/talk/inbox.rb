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

    def unanswered_question
      name = report_names.last or return nil
      question = JSON.parse(File.read(path(name)))["question"] or return nil
      replies = path(replies_name(name))
      return nil if File.exist?(replies) && !JSON.parse(File.read(replies)).empty?
      question["text"]
    end

    def write(report)
      file = create(report)
      remove_old
      file
    end

    private

    # 理由: File.link は同じ名前があると失敗するので、同時に書いても前の報告を上書きしない。名前は秒までなので、次の秒まで待つ
    def create(report)
      temporary = path(".#{Process.pid}.tmp")
      loop do
        now = Time.now.getlocal(JST)
        File.write(temporary, JSON.pretty_generate(report.merge("at" => now.iso8601)))
        file = path(now.strftime("%Y%m%d-%H%M%S.json"))
        begin
          File.link(temporary, file)
          return file
        rescue Errno::EEXIST
          sleep 0.1
        end
      end
    ensure
      FileUtils.rm_f(temporary)
    end

    def remove_old
      report_names[...-KEEP]&.each do |name|
        FileUtils.rm_f([path(name), path(replies_name(name))])
      end
    end

    def report_names = Dir.children(@folder).grep(REPORT_FILE).sort
    def replies_name(name) = name.sub(/\.json\z/, ".replies.json")
    def path(name) = File.join(@folder, name)
  end
end
