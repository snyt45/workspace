require "strscan"

class ShellLexer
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

  def self.segments(text)
    lexer = new(text)
    lexer.readable? ? lexer.segments : split_roughly(text)
  end

  def self.split_roughly(text) = text.split(/[\n;|&()]/).map { it.delete(%q('"\\)).split }.reject(&:empty?)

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
    when @scanner.scan(/&>>?|>>|>&|<&|>\||>|</) then redirect(@scanner.matched)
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

  def redirect(operator)
    @word = nil if @word&.match?(/\A\d+\z/) && !operator.start_with?("&")
    end_word
    return if %w[>& <&].include?(operator) && @scanner.scan(/[0-9]+|-/)

    @scanner.scan(/[ \t]*/)
    nil while @scanner.scan(/'[^']*'|"(?:\\.|[^"\\])*"|\\.|[^\s;|&()<>'"\\]+/m)
  end

  def give_up
    @readable = false
    @scanner.terminate
  end
end
