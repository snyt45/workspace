require "strscan"

module GitCommand
  Action = Data.define(:kind, :dir, :all, :args)

  PREFIXES = %w[if elif while until then do else { ! time command exec].freeze
  GIT = %r{\A(?:.*/)?git\z}

  module_function

  # 例: "cd a && git -C b commit -am x; git push" → [commit(a/b, all), push(a)]
  def actions(command, start_dir)
    dir = start_dir
    segments(command).filter_map do |tokens|
      tokens.shift while tokens.first&.match?(/\A\w+=/) || PREFIXES.include?(tokens.first)
      if tokens.first == "cd" && tokens[1]
        dir = File.expand_path(tokens[1], dir)
        next nil
      end
      action_of(tokens, dir)
    end.uniq
  end

  def segments(command)
    lexer = Lexer.new(command)
    lexer.readable? ? lexer.segments : split_roughly(command)
  end

  def split_roughly(command) = command.split(/[\n;|&()]/).map { it.delete(%q('"\\)).split }.reject(&:empty?)

  def action_of(tokens, dir)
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
    end
  end

  class Lexer
    HEREDOC = /<<[-~]?[ \t]*(?:'([^']*)'|"([^"]*)"|([^\s;|&()<>]+))/

    attr_reader :segments

    def initialize(text)
      @scanner = StringScanner.new(text)
      @segments = []
      @tokens = []
      @word = nil
      @heredocs = []
      @readable = true
      read until @scanner.eos?
      end_segment
    end

    def readable? = @readable

    private

    def read
      case
      when @scanner.scan(/'([^']*)'/) then add(@scanner[1])
      when @scanner.scan(/"((?:\\.|[^"\\])*)"/m) then add(@scanner[1].gsub(/\\(.)/m, '\1'))
      when @scanner.scan(/['"]/) then give_up
      when @scanner.scan(/\\\n/) then nil
      when @scanner.scan(/\\(.)/m) then add(@scanner[1])
      when @scanner.scan(/\$\(\(.*?\)\)/m) then add("")
      when @scanner.scan(/<<</) then end_word
      when @scanner.scan(HEREDOC) then (end_word; @heredocs << (@scanner[1] || @scanner[2] || @scanner[3]))
      when @word.nil? && @scanner.scan(/#[^\n]*/) then nil
      when @scanner.scan(/\n/) then (end_segment; skip_bodies)
      when @scanner.scan(/[;|&()]/) then end_segment
      when @scanner.scan(/[ \t]+/) then end_word
      else add(@scanner.getch)
      end
    end

    def add(text) = (@word ||= +"") << text

    def end_word
      @tokens << @word if @word
      @word = nil
    end

    def end_segment
      end_word
      @segments << @tokens unless @tokens.empty?
      @tokens = []
    end

    def skip_bodies
      @heredocs.shift.then { skip_body(it) } until @heredocs.empty?
    end

    def skip_body(delimiter)
      give_up unless @scanner.scan_until(/^[ \t]*#{Regexp.escape(delimiter)}[ \t]*(?:\n|\z)/)
    end

    def give_up
      @readable = false
      @scanner.terminate
    end
  end
end
