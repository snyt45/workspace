class Gate
  class Screen
    LABEL_WIDTH = 9
    TIME_COLUMN = 56

    attr_reader :text

    def initialize(io = $stderr)
      @io = io
      @text = +""
    end

    def line(text)
      @text << "#{text}\n"
      @io.puts(text)
    end

    def row(label, text, seconds = nil)
      body = seconds ? "#{text.ljust(TIME_COLUMN - 1)} #{format('%.1fs', seconds)}" : text
      line("#{label.to_s.ljust(LABEL_WIDTH)}#{body}".rstrip)
    end

    def finish(summary, seconds)
      line("")
      line("#{summary.ljust(TIME_COLUMN + LABEL_WIDTH)} #{format('%.1fs', seconds)}")
    end
  end
end
