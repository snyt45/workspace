require "cgi/escape"
require_relative "choice"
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
      tables = @questions.each.with_index(1).filter_map { |question, number| table(question, number) if question["example"] }
      tables.empty? ? "" : "#{tables.join}#{SCRIPT}"
    end

    private

    def table(question, number)
      <<~HTML
        <section class="talk-choice" data-question="#{number}">
        <p class="talk-opened" hidden>右で開いている質問</p>
        <h2>#{escape(question['text'])}</h2>
        <p>例: #{marked(question['example'])}</p>
        #{outcomes(question)}<dl>#{details(question, number).map { |name, value| "<dt>#{name}</dt><dd>#{value}</dd>" }.join}</dl>
        </section>
      HTML
    end

    def outcomes(question)
      return "" unless question["outcomes"]
      rows = question["answers"].zip(question["outcomes"]).map { |answer, outcome| row(answer, outcome, answer == question["recommended"]) }
      "<table><tr><th>答え</th><th>どうなるか</th></tr>#{rows.join}</table>\n"
    end

    def row(answer, outcome, recommended)
      tag = %(<br><span class="talk-tag">すすめる答え</span>) if recommended
      "<tr#{%( class="talk-best") if recommended}><td>#{escape(answer)}#{tag}</td><td>#{marked(outcome)}</td></tr>"
    end

    def details(question, number)
      [
        why(question["why"]),
        (["前の決定", marked(question["decided"])] if question["decided"]),
        (["根拠", evidence_html(number)] if question["evidence"]),
      ].compact
    end

    def evidence_html(number)
      items = (@evidence[number - 1] || []).map { |shown| evidence_item(shown) }
      items.each_with_index.map do |(html, block), index|
        previous = index.positive? ? items[index - 1] : nil
        "#{previous && !previous[1] && !block ? '<br>' : ''}#{html}"
      end.join
    end

    def evidence_item(shown)
      return [marked(shown.entry.written), false] unless shown.excerpt
      [EvidenceHtml.new(shown).details, true]
    end

    def why(text)
      return ["推す理由", escape(text.delete_prefix(Choice::REASON))] if text.start_with?(Choice::REASON)
      ["推し", escape("未確認。#{text.delete_prefix(Choice::UNSURE)}")]
    end

    def marked(text) = escape(text).gsub(CODE, '<code>\1</code>')
    def escape(text) = CGI.escapeHTML(text)
  end
end
