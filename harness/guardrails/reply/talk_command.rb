require_relative "../lib/shell_lexer"

module Reply
  class TalkCommand
    TALK = %r{\A(?:.*/)?talk\z}
    ENV_ASSIGNMENT = /\A[A-Za-z_]\w*=/

    def self.report?(command) = new(command).report?

    def initialize(command)
      @command = command
    end

    def report?
      segments.any? { |tokens| report_segment?(tokens) }
    end

    private

    def segments = ShellLexer.segments(@command)

    def report_segment?(tokens)
      tokens = tokens.drop_while { it.match?(ENV_ASSIGNMENT) }
      tokens.first&.match?(TALK) && write_options?(tokens.drop(1))
    end

    def write_options?(args)
      replace = false
      html = false
      until args.empty?
        case args.shift
        when "--replace"
          return false if replace
          replace = true
        when "--html"
          return false if html || args.empty?
          html = true
          args.shift
        else
          return false
        end
      end
      true
    end
  end
end
