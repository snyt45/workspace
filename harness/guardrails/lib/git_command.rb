require_relative "shell_lexer"

class GitCommand
  Action = Data.define(:kind, :dir, :all, :args)

  PREFIXES = %w[if elif while until then do else { ! time command exec].freeze
  GIT = %r{\A(?:.*/)?git\z}

  def initialize(command, start_dir)
    @command = command
    @dir = start_dir
  end

  # 例: "cd a && git -C b commit -am x; git push" → [commit(a/b, all), push(a)]
  def actions
    segments.filter_map { read(it) }.uniq
  end

  private

  def segments
    lexer = ShellLexer.new(@command)
    lexer.readable? ? lexer.segments : split_roughly
  end

  def split_roughly = @command.split(/[\n;|&()]/).map { it.delete(%q('"\\)).split }.reject(&:empty?)

  def read(tokens)
    drop_prefixes(tokens)
    return change_dir(tokens[1]) if tokens.first == "cd" && tokens[1]

    git_action(tokens)
  end

  def drop_prefixes(tokens)
    tokens.shift while tokens.first&.match?(/\A\w+=/) || PREFIXES.include?(tokens.first)
  end

  def change_dir(path)
    @dir = File.expand_path(path, @dir)
    nil
  end

  def git_action(tokens)
    return nil unless tokens.shift&.match?(GIT)

    dir = @dir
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
    end
  end
end
