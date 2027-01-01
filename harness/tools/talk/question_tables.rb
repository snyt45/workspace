require "cgi/escape"
require_relative "evidence_html"
require_relative "question"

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
      tables = @questions.each.with_index(1).map { |question, number| box(question, number) }
      tables.empty? ? "" : "#{tables.join}#{SCRIPT}"
    end

    private

    def box(question, number)
      <<~HTML
        <section class="talk-choice" data-question="#{number}">
        <p class="talk-opened" hidden>右で開いている質問</p>
        <p class="talk-purpose">#{marked(question['purpose'])}</p>
        <h2>#{marked(question['ask'])}</h2>
        #{recommendation(question)}
        #{comparison(question)}<p class="talk-meanwhile"><b>返事が無い間</b> #{marked(question['meanwhile'])}</p>
        #{evidence(question, number)}</section>
      HTML
    end

    def recommendation(question)
      reason = question["why"].delete_prefix(Question::RECOMMENDATION)
      head = "おすすめは未確認。"
      head = "おすすめは「#{escape(question['recommended'])}」。" if question["recommended"]
      reason = reason.sub(Question::UNSURE, "").strip unless question["recommended"]
      %(<div class="talk-rec"><b>#{head}</b>#{escape(reason)}</div>)
    end

    def comparison(question)
      return "" if question["answers"].empty?
      pick = question["answers"].index(question["recommended"])
      head = question["answers"].each_with_index.map { |answer, index| cell("th", escape(answer), index == pick) }
      body = question["rows"].map do |point, *values|
        cells = values.each_with_index.map { |value, index| cell("td", marked(value), index == pick) }
        "<tr><th>#{marked(point)}</th>#{cells.join}</tr>"
      end
      "<table><thead><tr><th></th>#{head.join}</tr></thead><tbody>#{body.join}</tbody></table>\n"
    end

    def cell(tag, html, picked) = "<#{tag}#{%( class="talk-pick") if picked}>#{html}</#{tag}>"

    def evidence(question, number)
      return "" unless question["evidence"]
      %(<div class="talk-evidence">#{evidence_html(number)}</div>\n)
    end

    def evidence_html(number)
      shown = @evidence[number - 1] || []
      return "根拠: #{shown.map { |item| marked(item.entry.written) }.join('<br>')}" if shown.none?(&:excerpt)
      items = shown.map { |item| EvidenceHtml::Item.new(text_html: nil, places: [item]) }
      EvidenceHtml.new("根拠 #{shown.size}件", items).details
    end

    def marked(text) = escape(text).gsub(CODE, '<code>\1</code>')
    def escape(text) = CGI.escapeHTML(text)
  end
end
