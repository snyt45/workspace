require "fileutils"
require "json"
require_relative "../lib/report_store"

module Talk
  class StoredReport
    PAGE = "html"
    TEXT = "md"
    REPLIES = "replies.json"
    COMMENTS = "comments.json"
    OLD_IMAGE = "png"

    attr_reader :name

    def self.at(path) = new(File.dirname(path), File.basename(path))
    def self.written_at(folder, time) = new(folder, time.strftime("%Y%m%d-%H%M%S.json"))

    def initialize(folder, name)
      @folder = folder
      @name = name
    end

    def path = in_folder(name)
    def text_file = in_folder(beside(TEXT))

    # 理由: File.link は同じ名前があると失敗するので、同時に書いても前の報告を上書きしない。JSON を最後に置くので、読む側は書きかけを見ない
    def write(fields, page:, text:)
      json = JSON.pretty_generate(fields.merge("page" => beside(PAGE)))
      with_temporaries(page_file => page, text_file => text, path => json) { |links| link_all(links) }
    end

    def work_name = fields["topic"] || fields["title"]

    def unanswered?
      questions = fields.fetch("questions", [])
      return questions.any? { !it["from"] } if replies.empty?
      open = replies.last.fetch("open", [])
      questions.each.with_index(1).any? { |question, number| !question["from"] && open.include?(number) }
    end

    def replies = File.exist?(replies_file) ? JSON.parse(File.read(replies_file)) : []

    def comments
      return [] unless File.exist?(comments_file)
      parsed = JSON.parse(File.read(comments_file))
      parsed.is_a?(Array) ? parsed : []
    rescue JSON::ParserError, SystemCallError
      []
    end

    def record(reply)
      return unless unanswered?
      existed = File.exist?(replies_file)
      with_temporaries(replies_file => JSON.pretty_generate([*replies, reply])) do |links|
        existed ? File.rename(*links.first) : File.link(*links.first)
      end
      replies_file
    rescue Errno::EEXIST
      retry
    end

    def remove
      FileUtils.rm_f([path, replies_file, comments_file, page_file, text_file, in_folder(beside(OLD_IMAGE))])
    end

    private

    def page_file = in_folder(beside(PAGE))
    def replies_file = in_folder(beside(REPLIES))
    def comments_file = in_folder(beside(COMMENTS))

    def fields
      @fields ||= JSON.parse(File.read(path))
    rescue Errno::ENOENT
      @fields = {}
    end

    def with_temporaries(contents)
      links = contents.keys.each_with_index.to_h { |file, index| [in_folder(".#{Process.pid}.#{index}.tmp"), file] }
      links.each { |temporary, file| File.write(temporary, contents[file]) }
      yield links
    ensure
      FileUtils.rm_f(links.keys) if links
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

    def beside(extension) = ReportStore.beside(name, extension)
    def in_folder(file) = File.join(@folder, file)
  end
end
