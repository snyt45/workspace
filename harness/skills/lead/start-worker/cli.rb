require "optparse"
require_relative "../../../tools/lib/hc"
require_relative "failure"
require_relative "rules"
require_relative "starter"

module StartWorker
  Options = Data.define(:frame, :separate, :claude, :model, :plan, :folder)

  class Cli
    USAGE = <<~TEXT
      start-worker - start one worker claude in this herdr space, with a name and the worker rules
      usage: start-worker [--separate] [--claude] [--model <alias>] [--plan <plan>] <folder>   (the task text on stdin)
             start-worker --frame [--separate] [<folder>]
        <folder>     where the worker works
        --separate   <folder> is the worker's own place, not a checkout shared with other workers
        --claude     always start claude (for figures and reviews); without it, claude or cxgo is chosen by the usage pace
        --model      model alias (default: sonnet)
        --plan       the work's plan file; a .yml goes through gate plan and gate start first, a .md only gives the number in its name for the task label
        --frame      print only the worker rules, <名前>（<連絡先>） left blank, for a sub-agent's request; starts nothing
      Only inside herdr-app. The worker joins the tab "workers <space>" of this terminal's space: the 1st makes the tab, the next split it (right, then each side down; #{Starter::MAX_WORKERS} at most).
      It names the worker (and this terminal, if it has no name), waits up to 60 seconds (START_WORKER_WAIT_SECONDS) for it to start working, and prints name, terminal, pane.
      Nothing is started when: not in herdr, no folder, no task, the space has #{Starter::MAX_WORKERS} workers, no free name, the plan file is missing or its name has no plan number.
      When it started but stalled (confirmation, no start in time, ended), it exits 1 with the terminal and the end of its screen; the terminal is left running, nothing is answered or sent again.
    TEXT

    USAGE_LINE = "usage: start-worker [--separate] [--claude] [--model <alias>] [--plan <plan>] <folder> (start-worker --help)"

    def initialize(args, own_terminal: ENV["HC_TERMINAL_ID"].to_s)
      @args = args
      @own_terminal = own_terminal
    end

    def call
      return show_usage if @args == ["-h"] || @args == ["--help"]
      options = parse_options
      options.frame ? print_frame(options) : Starter.new(options, own_terminal: @own_terminal).call
      0
    rescue Failure, Hc::Failed => e
      warn "start-worker: #{e.message}" unless e.message.empty?
      1
    end

    private

    def show_usage
      puts USAGE
      0
    end

    FLAGS = %i[frame separate claude].freeze
    VALUE_OPTIONS = %i[model plan].freeze
    OPTION_NAMES = (FLAGS + VALUE_OPTIONS).map { |name| "--#{name}" }.freeze

    def parse_options
      raise Failure, USAGE_LINE if @args.any? { |arg| arg.start_with?("-") && !OPTION_NAMES.include?(arg) }
      found = { frame: false, separate: false, claude: false, model: "sonnet", plan: nil }
      parser = OptionParser.new do |o|
        FLAGS.each { |flag| o.on("--#{flag}") { found[flag] = true } }
        VALUE_OPTIONS.each { |flag| o.on("--#{flag} VALUE") { found[flag] = it } }
      end
      folder, *rest = parser.parse(@args)
      raise Failure, USAGE_LINE if rest.any? || (folder.nil? && (!found[:frame] || found[:separate]))
      Options.new(folder:, **found)
    rescue OptionParser::ParseError
      raise Failure, USAGE_LINE
    end

    def print_frame(options)
      puts Rules.new(own_terminal: @own_terminal, separate: options.separate, folder: options.folder).text
    end
  end
end
