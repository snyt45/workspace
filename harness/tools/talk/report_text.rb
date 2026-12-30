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
      choice = !fields["example"].nil?
      [
        "### #{fields['text']}",
        (choice ? line("example", fields) : fields["why"]),
        *answers(fields),
        (fields["why"] if choice),
        *["decided", "evidence", *Confirmation::FIELDS.values, *Question::META.values].map { line(it, fields) },
      ].compact.join("\n")
    end

    def answers(fields)
      fields["answers"].zip(fields["outcomes"].to_a).map { |answer, outcome| "- #{[answer, outcome].compact.join(': ')}" }
    end

    def line(key, fields) = ("#{Question::FIELDS.key(key)}: #{fields[key]}" if fields[key])
  end
end
