require_relative "../lib/git_command"
require_relative "../lib/shell_lexer"

module ReportFiles
  class Send
    HEREDOC_ARGUMENT = /
      (?:
        "\$\([ \t]*cat[ \t]+<<-?[ \t]*(?<quote>['"]?)(?<delimiter>[A-Za-z_][A-Za-z0-9_]*)\k<quote>[ \t]*\n(?<body>.*?)\n[ \t]*\k<delimiter>[ \t]*\n?[ \t]*\)"
        |
        \$\([ \t]*cat[ \t]+<<-?[ \t]*(?<quote2>['"]?)(?<delimiter2>[A-Za-z_][A-Za-z0-9_]*)\k<quote2>[ \t]*\n(?<body2>.*?)\n[ \t]*\k<delimiter2>[ \t]*\n?[ \t]*\)
      )
    /mx
    OPTION_ARGUMENTS = { "--if" => 1, "--timeout" => 1 }.freeze
    FLAGS = %w[--force --json --wait].freeze

    def initialize(command)
      @command = command
    end

    def messages
      lexer = ShellLexer.new(quoted_heredoc_arguments)
      return nil unless lexer.readable?

      lexer.segments.filter_map { |tokens| message_from(tokens) }
    end

    private

    def quoted_heredoc_arguments
      @command.gsub(HEREDOC_ARGUMENT) do
        match = Regexp.last_match
        body = match[:body] || match[:body2]
        "'#{body.gsub("'") { "'\\''" }}'"
      end
    end

    def message_from(tokens)
      tokens = tokens.dup
      GitCommand.drop_prefixes(tokens)
      return unless hc_send?(tokens)

      positional_arguments(tokens.drop(2))[1]
    end

    def hc_send?(tokens)
      tokens.first && File.basename(tokens.first) == "hc" && tokens[1] == "send"
    end

    def positional_arguments(args)
      rest = args.dup
      positional = []
      while (token = rest.shift)
        if token.start_with?("--if=", "--timeout=") || FLAGS.include?(token)
          next
        elsif OPTION_ARGUMENTS.key?(token)
          rest.shift(OPTION_ARGUMENTS[token])
        else
          positional << token
        end
      end
      positional
    end
  end
end
