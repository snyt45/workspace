require_relative "commands"
require_relative "../lib/failure"
require_relative "say"
require_relative "repository"

module Wt
  class Cli
    USAGE = <<~TEXT
      wt - create and remove per-task worktrees, and run the services of a checkout

        wt new <branch>              create a worktree, run wt_prepare and wt_start, open a herdr space, print JSON
        wt rm [-f] <branch>          run wt_stop and wt_cleanup, remove it, close its herdr space, delete its branch
        wt start [<branch>]          run wt_start and print JSON (no branch: this checkout)
        wt stop [<branch>]           run wt_stop (no branch: this checkout)
        wt ls                        JSON of main and worktrees: wt_log, info and state (running, stopped or partial
                                     with down: key=localhost:<port>; no port, no state)
        wt path <branch>             print the folder of a branch (the main checkout if it is open there)
        wt cd [<branch>]             move there (a zsh function over wt path; no branch: pick with fzf)

      .wt.sh rules and the commands called from it: #{File.expand_path("wt-sh.md", __dir__)}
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
