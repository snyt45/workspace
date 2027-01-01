require_relative "switcher"
require_relative "../../../tools/lib/failure"

module Handoff
  class Cli
    USAGE = "usage: handoff-lead [--cxgo] < <handoff text file>   (handoff-lead --help)"
    HELP = <<~TEXT
      handoff-lead - replace this repository's lead with a new lead in the same herdr space
      usage: handoff-lead [--cxgo] < <handoff text file>
        --cxgo   always start cxgo (default: the same agent as the current lead)
      Reads the handoff text from stdin and writes it to ~/.cache/lead-handoff/<date>-<time>-<new lead name>.txt,
      with the fixed opening (the new lead's name and number, replying "引き継いだ" first, starting the work at once).
      It starts the new lead in a new tab of your space at the repository's main checkout, named in its pane and name label,
      with --permission-mode auto --model opus (and --strict-mcp-config --no-chrome in dotfiles), and gives it the one line
      "/lead <path> を読んで引き継いでください" as its first task.
      When the new lead marks its terminal with the handoff label, it moves the workers' lead label to the new lead,
      tells the workers the new contact and to send again any report still unanswered, closes the idle shells
      in your tab, renames the tab to "old lead" when other panes stay in it, and closes your pane last.
      It waits up to 5 minutes: run it with a Bash timeout over 300 seconds (for example 360000 ms).
      If no reply arrives, it changes nothing, prints the new lead's number and the end of its screen, and exits 1.
    TEXT

    def initialize(args, own_terminal: ENV["HC_TERMINAL_ID"].to_s, input: $stdin)
      @args, @own_terminal, @input = args, own_terminal, input
    end

    def call
      if @args == ["--help"] || @args == ["-h"]
        puts HELP
        return 0
      end
      cxgo = parse_options
      raise Failure, "not inside herdr (HC_TERMINAL_ID is not set)" if @own_terminal.empty?
      Switcher.new(@input.read, own_terminal: @own_terminal, cxgo:).call
      0
    rescue Failure, Hc::Failed, Repo::Failed, JSON::ParserError, KeyError, SystemCallError => e
      warn "handoff-lead: #{e.message}"
      1
    end

    private

    def parse_options
      raise Failure, USAGE unless @args.empty? || @args == ["--cxgo"]
      @args == ["--cxgo"]
    end
  end
end
