require_relative "shell_lexer"

class GitCommand
  Action = Data.define(:kind, :dir, :args, :added) do
    def initialize(kind:, dir:, args:, added: false) = super
  end

  PREFIXES = %w[if elif while until then do else { ! time command exec].freeze
  GIT = %r{\A(?:.*/)?git\z}
  GH = %r{\A(?:.*/)?gh\z}
  ENV_COMMAND = %r{\A(?:.*/)?env\z}
  STACK_PUSHERS = %w[push submit sync].freeze
  HEAD_MOVERS = %w[merge rebase cherry-pick revert am pull reset switch checkout].freeze
  PUSHES = %i[push stack_push stack_link].freeze
  SENDING = [*PUSHES, :pr_create].freeze

  def initialize(command, start_dir)
    @command = command
    @start_dir = start_dir
  end

  # 例: "cd a && git -C b commit -am x; git push" → [commit(a/b), push(a)]
  def actions = in_order.reject { it.kind == :move }.uniq

  def push_after_move? = in_order.reject { it.kind == :pr_create }.map(&:kind).drop_while { PUSHES.include?(it) }.intersect?(PUSHES)

  private

  def in_order
    dir = @start_dir
    @added = false
    segments.filter_map do |tokens|
      drop_prefixes(tokens)
      if tokens.first == "cd" && tokens[1]
        dir = File.expand_path(tokens[1], dir)
        next
      end

      tokens.first&.match?(GIT) ? git_action(tokens, dir) : gh_action(tokens, dir)
    end
  end

  def segments
    lexer = ShellLexer.new(@command)
    lexer.readable? ? lexer.segments : split_roughly
  end

  def split_roughly = @command.split(/[\n;|&()]/).map { it.delete(%q('"\\)).split }.reject(&:empty?)

  def drop_prefixes(tokens)
    loop do
      if tokens.first&.match?(ENV_COMMAND)
        tokens.shift
        tokens.shift while tokens.first&.start_with?("-")
      elsif tokens.first&.match?(/\A\w+=/) || PREFIXES.include?(tokens.first)
        tokens.shift
      else
        break
      end
    end
  end

  def git_action(tokens, dir)
    tokens.shift

    until tokens.empty?
      token = tokens.shift
      case token
      when "-C" then dir = File.expand_path(tokens.shift.to_s, dir)
      when "-c", "--git-dir", "--work-tree", "--namespace" then tokens.shift
      when /\A-/ then next
      else return subcommand_action(token, tokens, dir)
      end
    end
    nil
  end

  def subcommand_action(subcommand, args, dir)
    case subcommand
    when "add", "stage"
      @added = true
      nil
    when "commit" then Action.new(:commit, dir, args, @added)
    when "push" then Action.new(:push, dir, args)
    when *HEAD_MOVERS then Action.new(:move, dir, args)
    end
  end

  def gh_action(tokens, dir)
    return nil unless tokens.first&.match?(GH)

    tokens.shift
    subcommand, command, *args = tokens
    return Action.new(:pr_create, dir, args) if subcommand == "pr" && %w[create new].include?(command)
    return nil unless subcommand == "stack"
    return Action.new(:stack_link, dir, args) if command == "link"

    Action.new(:stack_push, dir, args) if STACK_PUSHERS.include?(command)
  end
end
