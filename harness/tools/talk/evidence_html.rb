require "cgi/escape"

module Talk
  class EvidenceHtml
    Item = Data.define(:text_html, :places)
    HtmlPlace = Data.define(:html)

    def initialize(title, items)
      @title = title
      @items = items
    end

    def details
      "<details><summary>#{escape(@title)}</summary><ul>#{@items.map { |item| item_html(item) }.join}</ul></details>"
    end

    private

    def item_html(item)
      "<li>#{text_html(item.text_html)}#{item.places.map { |place| place_html(place) }.join}</li>"
    end

    def text_html(text)
      "<p>#{text}</p>" unless text.nil? || text.empty?
    end

    def place_html(place)
      return %(<p class="path">#{place.html}</p>) if place.is_a?(HtmlPlace)
      [note_html(place.entry.note, place.entry), path_html(place.entry), code_html(place)].compact.join
    end

    def note_html(note, entry)
      return unless note
      return if place_text(entry) == entry.written.delete("`")
      "<p>#{escape(note)}</p>"
    end

    def path_html(entry)
      %(<p class="path">#{escape(place_text(entry))}</p>)
    end

    def place_text(entry)
      return entry.place_with_lines if entry.lines
      entry.commit? ? "コミット #{entry.place}" : entry.place
    end

    def code_html(shown)
      excerpt = shown.excerpt
      return unless excerpt
      colored = shown.highlighted || excerpt.lines.map { |line| escape(line) }
      lines = excerpt.lines.each_with_index.map do |_, offset|
        number = excerpt.first_line + offset
        css = excerpt.entry.lines.cover?(number) ? "l hit" : "l"
        %(<span class="#{css}"><span class="ln">#{number}</span>#{colored[offset] || ''}</span>)
      end
      "<pre><code>#{lines.join}</code></pre>"
    end

    def escape(text) = CGI.escapeHTML(text)
  end
end
