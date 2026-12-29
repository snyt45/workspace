require_relative "../lib/hc"
require_relative "failed"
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
        agent-files                                    pick with fzf (newest first, a preview on the right);
                                                       Enter opens it: a page (HTML, a report,
                                                       a drawn Markdown) in terminal-browser in this pane (Ctrl+O on
                                                       the page opens it in the default browser, Ctrl+Q closes it);
                                                       PDF with open; images
                                                       as a preview in this pane's place (q comes back); anything else
                                                       in nvim, read-only. Outside herdr-app: images with open.
                                                       Ctrl+O in the list opens a page in the default browser instead.
                                                       Without terminal-browser, outside herdr-app, or while another
                                                       agent-files page is open, pages open in the default browser.
                                                       Reports of every space (kind report; TALK_ROOT moves talk/) are listed
                                                       too: the preview is the report's .md (without one, the text of the page),
                                                       Enter and Ctrl+O open the page as above. They are not written to the history.
        agent-files add [--from <name>] <file> <title>
                                                       add a line to the history (the same file moves to the top)
                                                       and print the path that is opened later (the copy, if one is made).
                                                       A Markdown file (.md, .markdown) is drawn to one HTML file (the talk
                                                       report look: headings, tables, colored code; the CSS inside, no
                                                       outside file) and the copy is opened later.
                                                       A file under /tmp is copied now and the copy is opened later
                                                       (/tmp is gone after a restart); add it again after changing it.
                                                       HTML that links agent-files.css gets the shared look: it is copied
                                                       (wherever it is) with the CSS put inside as <style>
          --from <name>  who showed it (the agent's name). Left out, it is the name of this herdr-app terminal (hc get), or "-"
        agent-files from-reply                         for the Stop hook: read its JSON on stdin and add the files on their own lines
                                                       (a leading "- " and backquotes around them removed; inside code blocks not read).
                                                       Add a file the history has no line for (title: Markdown's first "# " heading,
                                                       HTML's <title>, else the file name). If it has one, add it again with the same title
                                                       and name only when the line has a copy that is gone or out of date.
                                                       Prints nothing. A missing file, a folder, and the copies here are skipped.
                                                       One failure does not stop the rest; it is one line on stderr
      The history is $XDG_STATE_HOME/reads.tsv (default ~/.local/state), its copies are in reads/ beside it.
      Adding takes a lock (reads.lock beside it) so that agents adding at the same time lose no line and no copy.
      It keeps the newest #{History::KEEP_LINES} lines.
    TEXT

    USAGE_LINE = "usage: agent-files | agent-files add [--from <name>] <file> <title> (agent-files --help)"

    def initialize(args, history: History.new)
      @args = args
      @history = history
    end

    def call
      return show_usage if usage_asked?
      run_command
      0
    rescue Cancelled
      1
    rescue Failed => e
      warn "agent-files: #{e.message}"
      1
    end

    private

    def usage_asked? = @args == ["-h"] || @args == ["--help"]

    def show_usage
      puts USAGE
      0
    end

    def run_command
      case @args.first
      when nil then Picker.new(Reports.new.entries + @history.entries).call
      when "add" then add_to_history
      when "from-reply" then from_reply
      else raise Failed, USAGE_LINE
      end
    end

    def add_to_history
      args = @args.drop(1)
      from = option(args, "--from") || own_name || "-"
      raise Failed, USAGE_LINE unless args.size == 2 && args.none? { it.start_with?("--") }
      puts @history.add(args[0], args[1], from)
    end

    def from_reply
      Reply.new(STDIN.read).paths.each do |path|
        add_if_needed(path)
      rescue StandardError => e
        warn "agent-files: #{path}: #{e.message.lines.first.to_s.strip}"
      end
    end

    def add_if_needed(path)
      return unless File.file?(path)
      source = File.realpath(path)
      return if @history.copy?(source) || @history.listed_and_fresh?(source)
      @history.refresh(source, FileKind.title_of(source), own_name || "-")
    end

    def option(args, name)
      index = args.index(name) or return nil
      raise Failed, USAGE_LINE unless args[index + 1]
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
