module TerminalOutput
  class Line
    JAPANESE = /[\p{Han}\p{Hiragana}\p{Katakana}\u3000-\u303F]/
    QUOTES = { ruby: %w[" '], shell: %w[" '], python: %w[" '], javascript: %w[" ' `] }.freeze
    COMMANDS = {
      ruby: [/\b(?:puts|warn|print|abort)\b(?!\s*[:=])/],
      shell: [/(?<![\w$.-])(?:echo|printf)(?![\w=.-])/],
      python: [/\bprint\s*\(/, /\bsys\.exit\s*\(/],
      javascript: [/\bconsole\.(?:log|error)\s*\(/]
    }.freeze
    Literal = Data.define(:start, :text)

    def initialize(text, language)
      @text = text
      @language = language
      @literals = []
      @masked = text.chars
    end

    def prints_japanese?
      scan
      code = @masked.join
      command_ends(code).any? { |finish| japanese_after?(finish) }
    end

    private

    def command_ends(code)
      COMMANDS.fetch(@language).flat_map do |pattern|
        code.to_enum(:scan, pattern).map { Regexp.last_match.end(0) }
      end
    end

    def japanese_after?(finish)
      @literals.any? { |literal| literal.start >= finish && literal.text.match?(JAPANESE) }
    end

    def scan
      index = 0
      while index < @text.length
        if quote_at?(index)
          closing = closing_quote(index)
          finish = closing ? closing + 1 : @text.length
          @literals << Literal.new(index, @text[(index + 1)...(closing || @text.length)])
          mask(index, finish)
          index = finish
        elsif comment_at?(index)
          mask(index, @text.length)
          break
        else
          index += 1
        end
      end
    end

    def comment_at?(index)
      case @language
      when :ruby, :python then @text[index] == "#"
      when :shell then @text[index] == "#" && (index.zero? || @text[index - 1].match?(/[[:space:];|&(]/))
      when :javascript then ["//", "/*"].include?(@text[index, 2])
      end
    end

    def quote_at?(index) = QUOTES.fetch(@language).include?(@text[index])

    def closing_quote(start)
      quote = @text[start]
      index = start + 1
      while index < @text.length
        return index if @text[index] == quote
        index += @text[index] == "\\" && !(quote == "'" && @language == :shell) ? 2 : 1
      end
      nil
    end

    def mask(from, to)
      (from...to).each { @masked[it] = " " }
    end
  end
end
