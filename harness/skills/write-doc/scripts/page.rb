require "cgi"

class Page
  Block = Struct.new(:tag, :text)

  BLOCK_TAGS = %w[h1 h2 h3 h4 p li td th pre dt dd summary]
  SKIP_TAGS = %w[head style script title]
  BODY_TAGS = BLOCK_TAGS - %w[h1 summary]
  OPENING, CLOSING, SENTENCE_END = "（「(『", "）」)』", "。！？"

  def initialize(html)
    found = Page.blocks_of(html).map { Block.new(it.tag, it.text.gsub(/[[:space:]]+/, " ").strip) }
    found = found.reject { it.text.empty? }
    first_h1 = found.index { it.tag == "h1" }
    @blocks = first_h1 ? found[first_h1..] : found
  end

  def first_sentence
    paragraph = after_title.find { it.tag == "p" }
    Page.sentences(paragraph&.text || "").first || ""
  end

  def numbers_in_conclusion = conclusion.scan(/(?<![A-Za-z0-9０-９])[0-9０-９]+(?![A-Za-z0-9０-９])/)

  def body_chars
    after_title.select { BODY_TAGS.include?(it.tag) }.map(&:text).join.gsub(/[[:space:]]/, "").length
  end

  def self.sentences(text)
    sentences = []
    current = ""
    depth = 0
    text.each_char do |char|
      current += char
      if OPENING.include?(char)
        depth += 1
      elsif CLOSING.include?(char) && depth > 0
        depth -= 1
      elsif SENTENCE_END.include?(char) && depth.zero?
        sentences << current.strip
        current = ""
      end
    end
    sentences << current.strip unless current.strip.empty?
    sentences
  end

  def self.blocks_of(html)
    blocks = []
    open = []
    skipping = 0
    html.gsub(/<!--.*?-->/m, "").gsub(%r{<(script|style)\b[^>]*>.*?</\1\s*>}im, "").scan(TOKEN) do |closing, tag, text|
      tag = tag&.downcase
      if text
        blocks[open.last].text += CGI.unescapeHTML(text) if skipping.zero? && !open.empty?
      elsif SKIP_TAGS.include?(tag)
        skipping += closing.empty? ? 1 : -1
      elsif BLOCK_TAGS.include?(tag) && closing.empty?
        blocks << Block.new(tag, +"")
        open << blocks.size - 1
      elsif BLOCK_TAGS.include?(tag)
        open.pop
      end
    end
    blocks
  end

  TOKEN = %r{<(/?)([A-Za-z][^\s/>]*)(?:"[^"]*"|'[^']*'|[^'">])*>|<![^>]*>|([^<]+|<)}

  private

  def after_title = @blocks.drop(1)

  def conclusion
    heading = @blocks.index { %w[h2 h3].include?(it.tag) && it.text.include?("結論") }
    return after_title.find { it.tag == "p" && it.text.length >= 100 }&.text || "" unless heading

    @blocks.drop(heading + 1).take_while { it.tag != "h2" }.map(&:text).join(" ")
  end
end
