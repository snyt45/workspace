require_relative "../lib/shell_lexer"
require_relative "../../tools/talk/write_options"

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
      tokens.first&.match?(TALK) && !Talk::WriteOptions.parse(tokens.drop(1)).nil?
    end
  end
end
