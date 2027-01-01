require_relative "question"

module Talk
  class ReportText
    def initialize(report, html_markdown:)
      @report = report
      @html_markdown = html_markdown
    end

    def to_s
      "#{[heading, @html_markdown, @report['body'], questions].reject { it.to_s.empty? }.join("\n\n")}\n"
    end

    private

    def heading = "# #{@report['title']}\n作業: #{@report['topic']}#{'、終了' if @report['done']}"

    def questions
      return if @report["questions"].empty?
      ["## #{Question::SECTION}", *@report["questions"].map { question(it) }].join("\n\n")
    end

    def question(fields)
      [
        "### #{fields['text']}",
        line("purpose", fields["purpose"]),
        line("ask", fields["ask"]),
        line("recommendation", fields["why"].delete_prefix(Question::RECOMMENDATION)),
        spaced_table(fields),
        line("meanwhile", fields["meanwhile"]),
        (line("evidence", fields["evidence"]) if fields["evidence"]),
      ].compact.join("\n")
    end

    def spaced_table(fields)
      return if fields["answers"].empty?
      rows = [["", *fields["answers"]], ["---"] * (fields["answers"].size + 1), *fields["rows"]]
      "\n#{rows.map { row(it) }.join("\n")}\n"
    end

    def row(cells) = "| #{cells.map { it.gsub('|', '\\|') }.join(' | ')} |"
    def line(key, value) = "#{Question::FIELDS.key(key)}: #{value}"
  end
end
