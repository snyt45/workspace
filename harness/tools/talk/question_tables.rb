require "cgi/escape"
require_relative "choice"
require_relative "confirmation"
require_relative "evidence_html"

module Talk
  class QuestionTables
    CODE = /`([^`]+)`/
    ANCHOR = "#talk-question-"
    # 理由: ページの中のリンクでも # が替わるので、番号の形でない # は見ない
    SCRIPT = <<~HTML
      <script>(()=>{const pick=()=>{const number=location.hash.match(/^#{ANCHOR}(\\d+)$/)?.[1];if(number===undefined)return
      for(const table of document.querySelectorAll("body>.talk-choice")){table.hidden=table.dataset.question!==number;table.querySelector(".talk-opened").hidden=table.hidden}}
      addEventListener("hashchange",pick);pick()})()</script>
    HTML

    def initialize(questions, evidence: [])
      @questions = questions
      @evidence = evidence
    end

    def to_html
      tables = @questions.each.with_index(1).filter_map { |question, number| box(question, number) }
      tables.empty? ? "" : "#{tables.join}#{SCRIPT}"
    end

    private

    def box(question, number)
      content = if question["trouble"] then confirmation(question)
                elsif question["example"] then choice(question, number)
                end
      return unless content
      <<~HTML
        <section class="talk-choice" data-question="#{number}">
        <p class="talk-opened" hidden>右で開いている質問</p>
        <h2>#{escape(question['text'])}</h2>
        #{content}
        </section>
      HTML
    end

    def choice(question, number)
      list = details(question, number).map { |name, value| "<dt>#{name}</dt><dd>#{value}</dd>" }.join
      "<p>例: #{marked(question['example'])}</p>\n#{outcomes(question)}<dl>#{list}</dl>"
    end

    def confirmation(question)
      [
        part("推す理由", question["why"].delete_prefix(Choice::REASON)),
        "<ul>#{question['answers'].map { item(it, it == question['recommended']) }.join}</ul>",
        *Confirmation::FIELDS.filter_map { |name, key| part(name, question[key]) if question[key] },
      ].join("\n")
    end

    def part(name, text) = "<h3>#{name}</h3>\n<p>#{escape(text)}</p>"
    def item(answer, recommended) = "<li>#{escape(answer)}#{" #{tag}" if recommended}</li>"
    def tag = %(<span class="talk-tag">すすめる答え</span>)

    def outcomes(question)
      return "" unless question["outcomes"]
      rows = question["answers"].zip(question["outcomes"]).map { |answer, outcome| row(answer, outcome, answer == question["recommended"]) }
      "<table><tr><th>答え</th><th>どうなるか</th></tr>#{rows.join}</table>\n"
    end

    def row(answer, outcome, recommended)
      "<tr#{%( class="talk-best") if recommended}><td>#{escape(answer)}#{"<br>#{tag}" if recommended}</td><td>#{marked(outcome)}</td></tr>"
    end

    def details(question, number)
      [
        why(question["why"]),
        (["前の決定", marked(question["decided"])] if question["decided"]),
        (["根拠", evidence_html(number)] if question["evidence"]),
      ].compact
    end

    def evidence_html(number)
      shown = @evidence[number - 1] || []
      return shown.map { |item| marked(item.entry.written) }.join("<br>") if shown.none?(&:excerpt)
      items = shown.map { |item| EvidenceHtml::Item.new(text_html: nil, places: [item]) }
      EvidenceHtml.new("根拠 #{shown.size}件", items).details
    end

    def why(text)
      return ["推す理由", escape(text.delete_prefix(Choice::REASON))] if text.start_with?(Choice::REASON)
      ["推し", escape("未確認。#{text.delete_prefix(Choice::UNSURE)}")]
    end

    def marked(text) = escape(text).gsub(CODE, '<code>\1</code>')
    def escape(text) = CGI.escapeHTML(text)
  end
end
