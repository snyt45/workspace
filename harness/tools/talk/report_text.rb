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
        fields["why"],
        *fields["answers"].to_a.map { "- #{it}" },
        *Question::META.filter_map { |label, key| "#{label}: #{fields[key]}" if fields[key] },
      ].compact.join("\n")
    end
  end
end
