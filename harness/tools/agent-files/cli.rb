require_relative "../lib/hc"
require_relative "../lib/failure"
require_relative "file_kind"
require_relative "history"
require_relative "picker"
require_relative "reply"
require_relative "reports"

module AgentFiles
  class Cli
    USAGE = <<~TEXT
      agent-files - the files agents showed you and the talk reports, newest first; pick one and open it
      usage:
        agent-files                                    pick with fzf and open it: a page (HTML, reports, drawn
                                                       Markdown) in terminal-browser (Ctrl+O default browser,
                                                       Ctrl+Q close) or the default browser; PDF/images with
                                                       open or a preview; anything else in nvim -R. Ctrl+O in
                                                       the list opens a page in the default browser. Reports of
                                                       every space (TALK_ROOT moves talk/) are listed too.
        agent-files add [--from <name>] <file> <title>  add a line and print the opened path: a Markdown copy drawn
                                                       as one HTML (CSS inside), a /tmp copy, or HTML linking
                                                       agent-files.css copied with the CSS inside. --from is
                                                       the agent's name (default: this terminal's name, else "-")
        agent-files from-reply                         for the Stop hook: add the files on their own lines of the
                                                       reply JSON on stdin (skip code blocks, "- " and
                                                       backquotes); titles from Markdown "# ", HTML <title>,
                                                       else the file name; failures are one stderr line each
      history: $XDG_STATE_HOME/reads.tsv (default ~/.local/state), copies in reads/ beside it (newest #{History::KEEP_LINES} lines)
    TEXT

    USAGE_LINE = "usage: agent-files | agent-files add [--from <name>] <file> <title> (agent-files --help)"

    def initialize(args, history: History.new)
      @args = args
      @history = history
    end

    def call
      if @args == ["-h"] || @args == ["--help"]
        puts USAGE
        return 0
      end
      run_command
      0
    rescue Cancelled
      1
    rescue Failure => e
      warn "agent-files: #{e.message}"
      1
    end

    private

    def run_command
      case @args.first
      when nil then Picker.new(Reports.new.entries + @history.entries).call
      when "add" then add_to_history
      when "from-reply" then from_reply
      else raise Failure, USAGE_LINE
      end
    end

    def add_to_history
      args = @args.drop(1)
      from = option(args, "--from") || own_name || "-"
      raise Failure, USAGE_LINE unless args.size == 2 && args.none? { it.start_with?("--") }
      puts @history.add(args[0], args[1], from)
    end

    def from_reply
      Reply.new(STDIN.read).paths.each do |path|
        @history.add_from_reply(path, own_name || "-")
      rescue StandardError => e
        warn "agent-files: #{path}: #{e.message.lines.first.to_s.strip}"
      end
    end

    def option(args, name)
      index = args.index(name) or return nil
      raise Failure, USAGE_LINE unless args[index + 1]
      args.slice!(index, 2).last
    end

    # herdr-app の端末の名前（hc get の labels.name）。hc が無い・名前が無いときは nil
    def own_name
      id = ENV["HC_TERMINAL_ID"].to_s
      return nil if id.empty?
      name = Hc.json("get", id, err: File::NULL).dig("labels", "name").to_s
      name.empty? ? nil : name
    rescue Hc::Failed, JSON::ParserError, Errno::ENOENT
      nil
    end
  end
end
