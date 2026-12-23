require_relative "../lib/hc"
require_relative "failed"
require_relative "picker"
require_relative "terminal"
require_relative "viewer"

module PeekAgent
  class Cli
    USAGE = <<~TEXT
      peek-agent - look at an hc terminal from this pane, without touching it
      usage: peek-agent [-r | -o] [<name or address>]
        peek-agent      attach to the terminal (you can type; its size follows this pane;
                        #{Viewer::HISTORY_LINES} lines from before you joined can be scrolled back)
        peek-agent -o   attach watch-only (hc attach --observe): nothing you type reaches it, its size does not change
        peek-agent -r   read what it printed so far, in nvim (read-only, at the end, :q to leave)
        peek-agent wren skip fzf: the terminal called wren (its hc name, its label name, or an address like t1pt)
      Without a name, fzf lists the live claude terminals (each lead first, its workers under it; this one left out) with the end of each screen as a preview.
      Ctrl+\\ leaves an attached terminal (Ctrl+¥ on a JIS keyboard); it keeps running.
      Closing fzf does nothing.
    TEXT

    USAGE_LINE = "usage: peek-agent [-r | -o] [<name or address>] (peek-agent --help)"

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
    rescue Failed, Hc::Failed => e
      warn "peek-agent: #{e.message}"
      1
    end

    private

    def usage_asked? = @args == ["-h"] || @args == ["--help"]

    def show_usage
      puts USAGE
      0
    end

    def flags = @args.select { it.start_with?("-") }

    def query = @args.reject { it.start_with?("-") }

    def check_arguments
      valid = (flags - %w[-r -o]).empty? && flags.uniq == flags && !(flags.include?("-r") && flags.include?("-o")) && query.size <= 1
      raise Failed, USAGE_LINE unless valid
    end

    def chosen_terminal = query.first ? @terminals.find(query.first) : Picker.new(@terminals.live).call

    def show(terminal)
      viewer = Viewer.new(terminal)
      if flags.include?("-r") then viewer.read
      elsif flags.include?("-o") then viewer.observe
      else viewer.attach
      end
    end
  end
end
