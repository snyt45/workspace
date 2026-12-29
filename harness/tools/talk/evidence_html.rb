require "cgi/escape"

module Talk
  class EvidenceHtml
    def initialize(shown, prefix: nil)
      @shown = shown
      @prefix = prefix
    end

    def details
      "<details><summary>#{summary}</summary><pre><code>#{code}</code></pre></details>"
    end

    private

    def summary
      parts = [@prefix, @shown.entry.note && escape(@shown.entry.note), "<code>#{escape(@shown.entry.place_with_lines)}</code>"]
      parts.compact.reject(&:empty?).join(" ")
    end

    def code
      excerpt = @shown.excerpt
      colored = @shown.highlighted || excerpt.lines.map { |line| escape(line) }
      excerpt.lines.each_with_index.map do |_, offset|
        number = excerpt.first_line + offset
        css = excerpt.entry.lines.cover?(number) ? "l hit" : "l"
        %(<span class="#{css}"><span class="ln">#{number}</span>#{colored[offset] || ''}</span>)
      end.join
    end

    def escape(text) = CGI.escapeHTML(text)
  end
end
