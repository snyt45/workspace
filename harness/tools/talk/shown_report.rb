require "cgi/escape"
require "json"
require_relative "failed"
require_relative "question_tables"
require_relative "stored_report"

module Talk
  class ShownReport
    def initialize(path)
      @path = File.expand_path(path)
    end

    def url(question) = question ? "#{page_url}#{QuestionTables::ANCHOR}#{question}" : page_url

    def markdown = written_markdown || ["# #{fields['title']}", fields["body"]].reject { it.to_s.empty? }.join("\n\n")

    def page_url
      name = fields["page"]
      file = name && File.expand_path(name, File.dirname(@path))
      raise Failed, "この報告にはページがありません: #{@path}" unless file && File.file?(file)
      "file://" + file.split("/", -1).map { CGI.escapeURIComponent(it) }.join("/")
    end

    private

    def written_markdown
      file = StoredReport.at(@path).text_file
      File.read(file) if File.file?(file)
    rescue SystemCallError => e
      raise Failed, "報告を読めません: #{e.message.lines.first.to_s.strip}"
    end

    def fields
      @fields ||= JSON.parse(File.read(@path))
    rescue SystemCallError, JSON::ParserError => e
      raise Failed, "報告を読めません: #{e.message.lines.first.to_s.strip}"
    end
  end
end
