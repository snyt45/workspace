require_relative "../../lib/hc"
require_relative "background_terminals"
require_relative "failure"
require_relative "url_wait"

module HcBg
  class Cli
    USAGE = <<~TEXT
      hc-bg - run the background programs of a project in hc terminals
      The project is the git top folder you are in (outside git, the current folder).

        hc-bg start <name> <command>...   run a command in a background terminal named <name>
                                          (up to 32 characters, e.g. feat-a-rails) and print that name
        hc-bg wait <name> <url>           wait 90 seconds (or HC_BG_WAIT_SECONDS) for the URL to answer
                                          with a success status, or show the last output of <name> and fail
        hc-bg restart <name>              from any folder, kill that terminal if it is running and start it
                                          again with the same command and folder (the newest one hc-bg started)
        hc-bg stop                        kill the terminals hc-bg started for this project and remove them from hc
    TEXT

    def initialize(args)
      @command, *@rest = args
    end

    def call
      return show_usage if ["-h", "--help"].include?(@command)
      run_command
      0
    rescue Failure, Hc::Failed => e
      warn "hc-bg: #{e.message}"
      1
    end

    private

    def show_usage
      puts USAGE
      0
    end

    def run_command
      case @command
      when "start" then start
      when "wait" then wait
      when "restart" then restart
      when "stop" then BackgroundTerminals.new.stop
      else raise Failure, "usage: hc-bg start|wait|restart|stop ... (hc-bg --help)"
      end
    end

    def start
      raise Failure, "usage: hc-bg start <name> <command>..." if @rest.size < 2
      name, *command = @rest
      puts BackgroundTerminals.new.start(name, command)
    end

    def wait
      raise Failure, "usage: hc-bg wait <name> <url>" unless @rest.size == 2
      UrlWait.new(*@rest).call
    end

    def restart
      raise Failure, "usage: hc-bg restart <name>" unless @rest.size == 1
      puts BackgroundTerminals.new.restart(@rest.first)
    end
  end
end
