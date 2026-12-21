require "optparse"
require_relative "commands"
require_relative "failure"
require_relative "say"
require_relative "repository"

module Wt
  class Cli
    USAGE = <<~TEXT
      wt - create and remove per-task worktrees, and run the services of a checkout

        wt new <branch>               create a worktree, prepare it, start it, open a herdr space, and print it as JSON
        wt rm  [-f] <branch>          stop it, clean up, then remove the worktree, close its herdr space and delete its branch
                                      (herdr spaces are touched only inside herdr: HC_TERMINAL_ID set and herdr-app on PATH)
        wt start [<branch>]           start a checkout and print it as JSON (no branch: the one you are in)
        wt stop [<branch>]            stop it (no branch: the one you are in)
        wt ls                         list the main checkout (first, "main": true) and the worktrees as JSON
                                      each with wt_log, the file the .wt.sh functions write to
                                      state: what the localhost:<port> values in its info are doing now
                                      (running: all listen, stopped: none, partial: some, and down lists
                                      the others as <key>=localhost:<port>; no port, no state)
        wt path <branch>              print the folder of a branch (the main checkout if it is open there)
        wt cd [<branch>]              move there (a zsh function over wt path; no branch: pick with fzf)

      .wt.sh runs the services of a checkout. Its rules, one per line:

        - put it in the main checkout and list it in .git/info/exclude
        - wt_prepare runs once, when wt new creates a worktree (never in the main checkout)
        - wt_start starts the servers and wt_stop stops them, in a worktree and in the main checkout alike
        - wt_cleanup removes what wt_prepare made outside the folder, before wt rm removes the worktree
        - a missing function is skipped
        - wt and the tools beside it (hc-bg) are found even when their folder is not on PATH
        - each runs at the top of the checkout with sh -e; a failure stops wt and shows the last 5 log lines
        - their output goes to wt.log in the checkout's git folder (git rev-parse --git-dir), not the screen
        - wt info key=value adds key to the JSON of wt new, wt start and wt ls
        - show each port you use as localhost:<port> in wt info (wt ls checks them, wt free-port skips them)
        - name values that several functions use at the top of the file
        - name values that only one function uses inside it, taking them with $(...)
        - write commands from top to bottom, with no branches or arithmetic (an until-sleep wait is fine)

      Called from .wt.sh

        wt copy-from-main <path>...   copy from the main checkout to the same place here (missing ones are skipped)
        wt info <key>=<value>...      add to the JSON of this checkout (branch, path, main, wt_log, state and down are taken)
        wt main                       print the folder of the main checkout
        wt name                       print this checkout's name for URLs and terminals: main for the main checkout,
                                      else lowercase letters, digits and -, at most 24 characters (feat-Foo_bar -> feat-foo-bar)
        wt free-port <port>           print the first port from <port> up that nothing listens on
                                      and no other checkout shows as localhost:<port> in its info
    TEXT

    ARGUMENTS = {
      "new" => "<branch>", "rm" => "[-f] <branch>", "start" => "[<branch>]", "stop" => "[<branch>]", "ls" => "", "path" => "<branch>",
      "copy-from-main" => "<path>...", "info" => "<key>=<value>...", "main" => "", "name" => "", "free-port" => "<port>",
    }

    def initialize(args)
      @args = args.dup
    end

    def call
      return show_usage if usage_asked?
      run_command
      0
    rescue Failure => error
      Say.announce error.message
      1
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts USAGE
      0
    end

    def run_command
      command = @args.shift
      force = false
      OptionParser::Officious.clear
      options = OptionParser.new
      options.on("-f") { force = true } if command == "rm"
      options.order!(@args)
      repository = Repository.locate
      commands = Commands.new(repository)
      dispatch(command, repository, commands, force)
    rescue OptionParser::ParseError
      raise Failure, usage_of(command)
    end

    def dispatch(command, repository, commands, force)
      case [command, *@args]
      in ["new", branch] then commands.new_worktree(branch)
      in ["rm", branch] then commands.remove_worktree(branch, force:)
      in ["start" | "stop" => action] then commands.run_recipe(action, repository.current_checkout)
      in ["start" | "stop" => action, branch] then commands.run_recipe(action, repository.checkout_of(branch))
      in ["ls"] then commands.list
      in ["path", branch] then commands.print_path(branch)
      in ["copy-from-main", _, *] then commands.copy_from_main(@args)
      in ["info", _, *] if @args.all?(/\A[^=]+=/) then repository.current_checkout.add_info(@args)
      in ["main"] then puts repository.main_checkout
      in ["name"] then puts repository.url_name_of(repository.current_checkout)
      in ["free-port", /\A\d+\z/ => port] then commands.free_port(port.to_i)
      else raise Failure, usage_of(command)
      end
    end

    def usage_of(command)
      return "usage: wt #{ARGUMENTS.keys.join('|')} ... (see wt --help)" unless ARGUMENTS.key?(command)
      "usage: wt #{command} #{ARGUMENTS[command]}".rstrip
    end
  end
end
