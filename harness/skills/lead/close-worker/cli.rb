require_relative "closer"
require_relative "../../../tools/lib/failure"

module CloseWorker
  class Cli
    USAGE = "usage: close-worker <name|number> (close-worker --help)"
    HELP = <<~TEXT
      close-worker - close one worker: check nothing is left, end its terminal, and remove its record
      usage: close-worker <name|number>
      It does not close when the terminal is not your worker (its lead label is not this terminal), is working,
      has its plan's gate open (its task label matches the open plan's number), or has uncommitted changes or
      commits not in main or remote in its own worktree. In the main checkout, uncommitted changes are listed and it closes.
      For cancelled work, run gate abort and wt rm first. There is no force option.
    TEXT

    def initialize(args, own_terminal: ENV["HC_TERMINAL_ID"].to_s)
      @args, @own_terminal = args, own_terminal
    end

    def call
      if @args == ["--help"] || @args == ["-h"]
        puts HELP
        return 0
      end
      raise Failure, USAGE unless @args.size == 1
      raise Failure, "not inside herdr (HC_TERMINAL_ID is not set)" if @own_terminal.empty?
      Closer.new(@args.first, own_terminal: @own_terminal).call
      0
    rescue Failure, Hc::Failed, Repo::Failed, JSON::ParserError, KeyError, SystemCallError => e
      warn "close-worker: #{e.message}"
      1
    end
  end
end
