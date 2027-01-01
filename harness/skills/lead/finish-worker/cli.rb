require_relative "finisher"
require_relative "../../../tools/lib/failure"
require_relative "../../../tools/lib/hc"

module FinishWorker
  class Cli
    USAGE = "usage: finish-worker <name|number> [--next <plan>] (finish-worker --help)"
    HELP = <<~TEXT
      finish-worker - commit one worker's work, merge it into main, confirm the merge, and close the worker
      usage: finish-worker <name|number>
             finish-worker <name|number> --next <plan>
        Runs gate ok in the worker's folder when its gate is open, then gate merge in the main checkout and looks for
        the merged: line. Waits up to #{Finisher::WAIT_SECONDS} seconds when the worker is still running, then closes it.
        Stops after commit without merging or closing when the main checkout's .gate has no push.before.
        Skips merge and closes the worker after commit when the worker works in the main checkout.
        --next commits, then runs gate plan and gate start for <plan>, sets the worker's task label, and sends it the plan.
        Stops without closing the worker or sending anything when gate ok, merge or the plan review fails.
        Does nothing for a terminal that is not your worker.
    TEXT

    def initialize(args, own_terminal: ENV["HC_TERMINAL_ID"].to_s)
      @args, @own_terminal = args, own_terminal
    end

    def call
      if @args == ["--help"] || @args == ["-h"]
        puts HELP
        return 0
      end
      query, next_plan = parse
      raise Failure, "not inside herdr (HC_TERMINAL_ID is not set)" if @own_terminal.empty?
      Finisher.new(query, own_terminal: @own_terminal, next_plan:).call
      0
    rescue Failure, Hc::Failed, Repo::Failed, Gate::Failed, JSON::ParserError, KeyError, SystemCallError => e
      warn "finish-worker: #{e.message}" unless e.message.empty?
      1
    end

    private

    def parse
      if @args.size == 1 && !@args.first.start_with?("-")
        [@args.first, nil]
      elsif @args.size == 3 && @args[1] == "--next" && !@args.first.start_with?("-") && !@args[2].empty?
        [@args.first, @args[2]]
      else
        raise Failure, USAGE
      end
    end
  end
end
