require "uri"
require_relative "failure"
require_relative "routes"
require_relative "switcher"

module PortlessSwitch
  class Cli
    USAGE = <<~TEXT
      portless-switch - point http://<name>.localhost at a running worktree or at any URL
      usage: portless-switch [<name> [<worktree> | <url> | --stopped <worktree>]]
        portless-switch                    list the names and where each one points
        portless-switch <name>             pick a running <worktree>.<name>.localhost with fzf
        portless-switch <name> <worktree>  point at the running <worktree>.<name>.localhost
        portless-switch <name> <url>       point at an http://<host>[:<port>] URL, running or not
        portless-switch <name> --stopped <worktree>
                                           if it points at <worktree>, move to the running one that started
                                           last, or to nothing when none runs
      The list has every name that was pointed somewhere or has a running worktree.
      In fzf the one it points at now comes first, marked with ●. If it points somewhere
      not listed, the header says where. Closing fzf changes nothing.
    TEXT

    USAGE_LINE = "usage: portless-switch [<name> [<worktree> | <url> | --stopped <worktree>]]"

    def initialize(args, switcher: Switcher.new)
      @args = args
      @switcher = switcher
    end

    def call
      return show_usage if ["-h", "--help"].include?(@args.first)
      run_command
      0
    rescue Cancelled
      1
    rescue Failure => e
      warn "portless-switch: #{e.message}"
      1
    end

    private

    def show_usage
      puts USAGE
      0
    end

    def run_command
      case @args
      in [] then list_targets
      in [name] unless name.start_with?("-") then @switcher.pick_and_switch(name)
      in [name, "--stopped", worktree] unless name.start_with?("-") then @switcher.leave(name, worktree)
      in [name, %r{\Ahttp://[^/]+/?\z} => url] unless name.start_with?("-") then @switcher.point_at_url(name, URI(url))
      in [name, worktree] unless name.start_with?("-") || worktree.match?(%r{\A-|[/:]}) then @switcher.point_at_worktree(name, worktree)
      else raise Failure, USAGE_LINE
      end
    end

    def list_targets
      routes = Routes.new
      hosts = routes.named_hosts
      return puts("no names yet: none points anywhere and no worktree is running") if hosts.empty?
      width = hosts.map(&:size).max
      hosts.each { |host| puts "http://#{host.ljust(width)} -> #{routes.target_of(host) || '(not set)'}" }
    end
  end
end
