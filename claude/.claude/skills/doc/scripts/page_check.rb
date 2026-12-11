#!/opt/homebrew/opt/ruby/bin/ruby
require "cgi"

USAGE = <<~TEXT.freeze
  page_check.rb - ユーザーが読むページ（Artifact の HTML）を、書いた後に数で調べる。判断はしない
  usage: page_check.rb <page.html>

  最初の文の読点  h1 の直後の段の、最初の文の読点（、）の数
  結論の数字      結論の段の、数字の並びの数。英字に隣り合う数字（4store、ipv4、7ms）は名前の一部として数えない。
                  結論の段は「結論」を含む見出しの下（次の h2 まで）。無ければ h1 の後で最初の、100字以上の段
  本文の字数      h1 より後の本文（段・項目・表・コード・見出し）の字数。空白は数えない
  上限は gold の実測（2026-12-10「返答を照合する仕組み」https://claude.ai/artifact/8zcYY7yjsnXZXQBX174X1c。
  ユーザーの評価「トップレベル」）。gold より悪くしない上限で、よい値の証明ではない。run1 は読点と数字が上限ちょうど。
  ng はユーザーへの知らせで、ページの良し悪しの判定ではない。
  検査ごとに1行「ok／ng 名前 実測 ≤ 上限 ms 見た物」。ng が1つでもあれば exit 1
TEXT

LIMITS = { "最初の文の読点" => 1, "結論の数字" => 2, "本文の字数" => 7677 }.freeze
BLOCK_TAGS = %w[h1 h2 h3 h4 p li td th pre dt dd summary].freeze
SKIP_TAGS = %w[head style script title].freeze
BODY_TAGS = BLOCK_TAGS - %w[h1 summary]
OPENING, CLOSING, SENTENCE_END = "（「(『", "）」)』", "。！？"

def main
  if ARGV == ["-h"] || ARGV == ["--help"]
    puts USAGE
    exit
  end
  abort "page_check: usage: page_check.rb <page.html>" unless ARGV.size == 1

  started = clock
  page = Page.new(File.read(ARGV[0], encoding: "UTF-8"))
  results = {
    "最初の文の読点" => measure { [page.first_sentence.count("、"), page.first_sentence] },
    "結論の数字" => measure { [page.numbers_in_conclusion.size, page.numbers_in_conclusion.join(" ")] },
    "本文の字数" => measure { [page.body_chars, ""] },
  }
  report(results, clock - started)
end

def measure
  started = clock
  value, seen = yield
  [value, seen, clock - started]
end

def report(results, total)
  ng = 0
  results.each do |name, (value, seen, ms)|
    ok = value <= LIMITS[name]
    ng += 1 unless ok
    why = !seen.empty? && !ok ? "  「#{seen[0, 60]}」" : ""
    puts format("%s  %s  %d ≤ %d  %.2fms%s", ok ? "ok" : "ng", name, value, LIMITS[name], ms, why)
  end
  puts format("検査 %d / ng %d（HTML を読む時間を含め %.1fms）", results.size, ng, total)
  exit 1 unless ng.zero?
end

class Page
  Block = Struct.new(:tag, :text)

  def initialize(html)
    found = Page.blocks_of(html).map { |block| Block.new(block.tag, block.text.gsub(/[[:space:]]+/, " ").strip) }
    found = found.reject { |block| block.text.empty? }
    first_h1 = found.index { |block| block.tag == "h1" }
    @blocks = first_h1 ? found[first_h1..-1] : found
  end

  def first_sentence
    paragraph = after_title.find { |block| block.tag == "p" }
    Page.sentences(paragraph ? paragraph.text : "").first || ""
  end

  def numbers_in_conclusion
    conclusion.scan(/(?<![A-Za-z0-9０-９])[0-9０-９]+(?![A-Za-z0-9０-９])/)
  end

  def body_chars
    after_title.select { |block| BODY_TAGS.include?(block.tag) }.map(&:text).join.gsub(/[[:space:]]/, "").length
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
      tag = tag && tag.downcase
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

  TOKEN = %r{<(/?)([A-Za-z][^\s/>]*)(?:"[^"]*"|'[^']*'|[^'">])*>|<![^>]*>|([^<]+|<)}.freeze

  private

  def after_title
    @blocks.drop(1)
  end

  def conclusion
    heading = @blocks.index { |block| %w[h2 h3].include?(block.tag) && block.text.include?("結論") }
    return (after_title.find { |block| block.tag == "p" && block.text.length >= 100 } || Block.new("p", "")).text unless heading

    @blocks.drop(heading + 1).take_while { |block| block.tag != "h2" }.map(&:text).join(" ")
  end
end

def clock
  Process.clock_gettime(Process::CLOCK_MONOTONIC) * 1000
end

main
