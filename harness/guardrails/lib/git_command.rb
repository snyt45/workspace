require_relative "shell_lexer"

class GitCommand
  Action = Data.define(:kind, :dir, :all, :args)

  PREFIXES = %w[if elif while until then do else { ! time command exec].freeze
  GIT = %r{\A(?:.*/)?git\z}
  GH = %r{\A(?:.*/)?gh\z}
  STACK_PUSHERS = %w[push submit sync].freeze
  HEAD_MOVERS = %w[merge rebase cherry-pick revert am pull reset switch checkout].freeze
  PUSHES = %i[push stack_push].freeze

  def initialize(command, start_dir)
    @command = command
    @start_dir = start_dir
  end

  # 例: "cd a && git -C b commit -am x; git push" → [commit(a/b, all), push(a)]
  def actions = in_order.reject { it.kind == :move }.uniq

  def push_after_move? = in_order.map(&:kind).drop_while { PUSHES.include?(it) }.intersect?(PUSHES)

  private

  def in_order
    dir = @start_dir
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
    tokens.shift while tokens.first&.match?(/\A\w+=/) || PREFIXES.include?(tokens.first)
  end

  def git_action(tokens, dir)
    return nil unless tokens.shift&.match?(GIT)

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
    when "commit" then Action.new(:commit, dir, args.any? { it == "--all" || it.match?(/\A-[a-zA-Z]*a/) }, args)
    when "push" then Action.new(:push, dir, false, args)
    when *HEAD_MOVERS then Action.new(:move, dir, false, args)
    end
  end

  def gh_action(tokens, dir)
    return nil unless tokens.first&.match?(GH)

    tokens.shift
    subcommand, command, *args = tokens
    Action.new(:stack_push, dir, false, args) if subcommand == "stack" && STACK_PUSHERS.include?(command)
  end
end
