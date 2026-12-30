require_relative "../lib/shell_lexer"

module Command
  class ExecutedText < ShellLexer
    Part = Data.define(:words, :stdin)
    SUBSTITUTION = /(?<!\\)(?:\$\(|`)/

    attr_reader :parts, :quoted_substitutions

    def initialize(text)
      @parts = []
      @quoted_substitutions = []
      @heredoc_queue = []
      @stdin = @piped = @opaque = false
      super
    end

    def opaque? = @opaque

    private

    def read
      note_opaque
      note_heredoc
      super
    end

    def note_opaque
      @opaque ||= @scanner.match?(/\A(?:\x60|\$[(]|\$'|[(]|\{(?:[ \t\n]|\z))/)
      @stdin ||= @scanner.peek(3) == "<<<"
      quoted = @scanner.check(/"(?:\\.|[^"\\])*"/m)
      return unless quoted
      inner = quoted[1...-1]
      @opaque ||= inner.match?(/(?<!\\)(?:\x60|\$[(][(])/) || inner.scan(/(?<!\\)\$[(]/).size > 1
      found = inner[/(?<!\\)\$[(](.*)\)/m, 1]
      @opaque ||= found ? !ExecutedText.new(found).readable? : inner.match?(/(?<!\\)\$[(]/)
      @quoted_substitutions << found if found && !@opaque
    end

    def note_heredoc
      return unless @scanner.peek(2) == "<<" && @scanner.peek(3) != "<<<" && @scanner.match?(HEREDOC)
      @stdin = true
      @heredoc_queue << @scanner.check(HEREDOC).match?(/['"\\]/)
    end

    def redirect(operator)
      @stdin = true if operator == "<"
      start = @scanner.pos
      super
      @opaque ||= @scanner.string.byteslice(start...@scanner.pos).to_s.match?(SUBSTITUTION)
    end

    def end_segment
      before = @segments.size
      super
      if @segments.size == before
        @piped ||= single_pipe?(@scanner.matched)
      else
        @parts << Part.new(@segments.last, @piped || @stdin)
        @piped = single_pipe?(@scanner.matched)
      end
      @stdin = false
    end

    def single_pipe?(separator) = separator == "|" && !@scanner.match?(/\|/) && !@scanner.string.byteslice(0, @scanner.pos).end_with?("||")

    def skip_body(delimiter)
      start = @scanner.pos
      quoted = @heredoc_queue.shift
      super(delimiter.delete_prefix("\\"))
      @opaque ||= !quoted && @scanner.string.byteslice(start...@scanner.pos).to_s.match?(SUBSTITUTION)
    end
  end
end
