require_relative "commands"
require_relative "failure"
require_relative "say"
require_relative "repository"

module Wt
  class Cli
    USAGE = <<~TEXT
      wt - create and remove per-task worktrees, and run the services of a checkout

        wt new <branch>              create a worktree, run wt_prepare and wt_start, open a herdr space, print JSON
        wt rm [-f] <branch>          run wt_stop and wt_cleanup, remove it, close its herdr space, delete its branch
                                     (herdr spaces are touched only inside herdr: HC_TERMINAL_ID set and herdr-app on PATH)
        wt start [<branch>]          run wt_start and print JSON (no branch: this checkout)
        wt stop [<branch>]           run wt_stop (no branch: this checkout)
        wt ls                        JSON of main and worktrees: wt_log, info and state (running, stopped or partial
                                     with down: key=localhost:<port>; no port, no state)
        wt path <branch>             print the folder of a branch (the main checkout if it is open there)
        wt cd [<branch>]             move there (a zsh function over wt path; no branch: pick with fzf)

      .wt.sh runs the services of a checkout. Its rules:

        - put it in the main checkout and list it in .git/info/exclude
        - wt_prepare runs once in wt new (never in the main checkout)
        - wt_start and wt_stop start and stop the servers, in a worktree and in the main checkout alike
        - wt_cleanup removes what wt_prepare made outside the folder, before wt rm removes the worktree
        - a missing function is skipped
        - wt and hc-bg are found even when their folder is not on PATH
        - each function runs at the top of the checkout with sh -e; a failure stops wt and shows the last 5 log lines
        - their output goes to wt.log in the checkout's git folder, not the screen
        - wt info key=value adds to the JSON of wt new, wt start and wt ls
        - show each port you use as localhost:<port> in wt info (wt ls checks them, wt free-port skips them)
        - name values that several functions use at the top of the file
        - name values that only one function uses inside it, taking them with $(...)
        - write commands from top to bottom, with no branches or arithmetic (an until-sleep wait is fine)

      Called from .wt.sh

        wt copy-from-main <path>...  copy from the main checkout to here (missing ones are skipped)
        wt info <key>=<value>...     add to the JSON (branch, path, main, wt_log, state and down are taken)
        wt main                      print the folder of the main checkout
        wt name                      print the name for URLs and terminals: main, else lowercase letters, digits and -, at most 24
        wt free-port <port>          print the first port from <port> up that nothing listens on and no other
                                     checkout shows as localhost:<port> in its info
    TEXT

    ARGUMENTS = {
      "new" => "<branch>", "rm" => "[-f] <branch>", "start" => "[<branch>]", "stop" => "[<branch>]", "ls" => "",
      "path" => "<branch>", "copy-from-main" => "<path>...", "info" => "<key>=<value>...", "main" => "", "name" => "",
      "free-port" => "<port>",
    }

    def initialize(args)
      @args = args.dup
    end

    def call
      if ["-h", "--help"].include?(@args.first)
        puts USAGE
        return 0
      end
      run_command
      0
    rescue Failure => error
      Say.announce error.message
      1
    end

    private

    def run_command
      command = @args.shift
      force = consume_options(command)
      repository = Repository.locate
      dispatch(command, repository, Commands.new(repository), force)
    end

    def consume_options(command)
      force = false
      while @args.first&.start_with?("-")
        option = @args.shift
        return force if option == "--"
        raise Failure, usage_of(command) unless command == "rm" && option == "-f"
        force = true
      end
      force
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
