require_relative "../lib/failure"
require_relative "../lib/hc"
require_relative "picker"
require_relative "terminal"
require_relative "viewer"

module PeekAgent
  class Cli
    USAGE = <<~TEXT
      peek-agent - attach to an hc terminal from this pane
      usage: peek-agent [<name or address>]
        peek-agent      attach to the terminal (you can type; its size follows this pane;
                        #{Viewer::HISTORY_LINES} lines from before you joined can be scrolled back)
        peek-agent wren skip fzf: the terminal called wren (its hc name, its label name, or an address like t1pt)
      Without a name, fzf lists the live claude terminals (each lead first, its workers under it; this one left out) with the end of each screen as a preview.
      Ctrl+\\ leaves an attached terminal (Ctrl+¥ on a JIS keyboard); it keeps running.
      Closing fzf does nothing.
    TEXT

    USAGE_LINE = "usage: peek-agent [<name or address>] (peek-agent --help)"

    def initialize(args, terminals: Terminals.new)
      @args = args
      @terminals = terminals
    end

    def call
      return show_usage if usage_asked?
      check_arguments
      show(chosen_terminal)
    rescue Cancelled
      1
    rescue Failure, Hc::Failed => e
      warn "peek-agent: #{e.message}"
      1
    end

    private

    def usage_asked? = @args == ["-h"] || @args == ["--help"]

    def show_usage
      puts USAGE
      0
    end

    def check_arguments
      raise Failure, USAGE_LINE unless @args.size <= 1 && !@args.first.to_s.start_with?("-")
    end

    def chosen_terminal = @args.first ? @terminals.find(@args.first) : Picker.new(@terminals.live).call

    def show(terminal) = Viewer.new(terminal).attach
  end
end
