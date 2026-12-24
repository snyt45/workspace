require_relative "../lib/shell_lexer"

module Command
  class ExecutedText < ShellLexer
    TALK_COMMANDS = ["echo", "printf", "cat", "grep", "rg", "git commit", "git grep", "git log", "hc send"].freeze
    READERS = %w[cat grep rg head tail wc sort uniq cut tr jq tee].freeze
    PIPE_READERS = [*READERS, "git", "hc"].freeze
    HEREDOC_READERS = [*PIPE_READERS, "python3", "ruby", "node"].freeze
    READ_OR_COPY_COMMANDS = [*HEREDOC_READERS - ["hc"], "echo", "printf", "cd", "ls", "mkdir", "cp", "mv", "diff"].freeze
    SHELLS = %w[sh bash zsh dash ksh fish su eval ssh].freeze
    STRING_RUNNERS = [*SHELLS, "xargs"].freeze
    PREFIXES = %w[if then do else while until ! {].freeze
    LITERAL_HEREDOC = /"\$\(cat <<-?[ \t]*(['"])(\w+)\1[ \t]*\n(?:(?![ \t]*\2[ \t]*\n).*\n)*[ \t]*\2[ \t]*\n\s*\)"/
    SUBSTITUTION = /(?<!\\)(?:\$\(|`|[<>]\()/
    UNQUOTED_HEREDOC = /<<-?+[ \t]*[^'"<\s\\]/
    DOLLAR_QUOTE = /\$'/
    PARTLY_QUOTED_HEREDOC = /<<-?[ \t]*(?:'[^']*'|"[^"]*")[^\s;|&()<>]/
    UNREADABLE_QUOTE = Regexp.union(DOLLAR_QUOTE, PARTLY_QUOTED_HEREDOC)
    DISCARDED_TARGET = %r{\A(?:\d+|-|[ \t]*/dev/null)?\z}

    Part = Data.define(:range, :words, :piped, :heredoc) do
      def name = File.basename(words[0])
      def talk? = [words[0], subcommand].any? { TALK_COMMANDS.include?(it) }
      def shell? = %w[. source].include?(name) || (!PIPE_READERS.include?(name) && words.any? { SHELLS.include?(File.basename(it)) })
      def runs_strings? = shell? || name.start_with?("$") || names_runner? || feeds_unknown?
      def may_run_files? = !talk? && !READ_OR_COPY_COMMANDS.include?(name) && !assignments_only?

      private

      def subcommand = (words[0, 2] == %w[git -C] ? ["git", *words.drop(3)] : words).first(2).join(" ")
      def names_runner? = !READERS.include?(name) && words.any? { STRING_RUNNERS.include?(File.basename(it)) }
      def assignments_only? = words.all? { it.match?(/\A\w+=/) }
      def feeds_unknown? = (piped && !PIPE_READERS.include?(name)) || (heredoc && !HEREDOC_READERS.include?(name))
    end

    def initialize(text)
      @parts = []
      @bodies = []
      @targets = []
      @from = 0
      super
    end

    def rest
      text = @scanner.string
      return unquoted(text) if feeds_shell?
      return text unless cuttable?

      cuts = [*@parts.select(&:talk?).map(&:range), *@bodies].sort_by { -it.begin }
      left = cuts.each_with_object(text.b) { |range, kept| kept[range] = "\n" }.force_encoding("UTF-8")
      [left, *@targets].join("\n")
    end

    private

    def feeds_shell? = readable? && @parts.any? { it.shell? && (it.piped || @bodies.any?) }
    def unquoted(text) = text.tr("'\"", " ")
    def cuttable? = readable? && !@opaque && @parts.none?(&:runs_strings?) && !may_run_written_file?
    def may_run_written_file? = writes_file? && @parts.any?(&:may_run_files?)
    def writes_file? = @targets.any? { !it.match?(DISCARDED_TARGET) } || @parts.any? { it.name == "tee" }

    def read
      return add("text") if @scanner.scan(LITERAL_HEREDOC)

      @opaque ||= substitution_ahead? || @scanner.match?(UNREADABLE_QUOTE)
      @expands ||= @scanner.match?(UNQUOTED_HEREDOC)
      @part_heredoc ||= @scanner.match?(HEREDOC)
      super
    end

    def substitution_ahead?
      @scanner.match?(SUBSTITUTION) || @scanner.check(/"(?:\\.|[^"\\])*"/m)&.match?(SUBSTITUTION)
    end

    def redirect(operator)
      start = @scanner.pos
      super
      target = @scanner.string.byteslice(start...@scanner.pos)
      @targets << target
      @opaque ||= target.match?(SUBSTITUTION)
    end

    def end_segment
      end_word
      add_part
      @part_heredoc = false
      @from = @scanner.pos
      super
    end

    def add_part
      words = @tokens.drop_while { PREFIXES.include?(it) }
      separator = @scanner.matched if @scanner.matched&.match?(/\A[;|&()\n]\z/)
      if words.empty?
        @opaque ||= @part_heredoc
      else
        stop = @scanner.pos - separator.to_s.bytesize
        @parts << Part.new(@from...stop, words, @pipes, @part_heredoc)
      end
      @pipes = single_pipe?(separator) unless still_waiting_for_piped_command?(words)
    end

    def still_waiting_for_piped_command?(words) = words.empty? && @pipes

    def single_pipe?(separator) = separator == "|" && !@scanner.match?(/\|/) && !@scanner.string.byteslice(0, @scanner.pos).end_with?("||")

    def skip_body(delimiter)
      start = @scanner.pos
      super(delimiter.delete_prefix("\\"))
      body = start...@scanner.pos
      @bodies << body
      @from = @scanner.pos
      @opaque ||= @expands && @scanner.string.byteslice(body).match?(SUBSTITUTION)
    end
  end
end
