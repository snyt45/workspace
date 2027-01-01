require_relative "../../lib/failure"
require_relative "picker"
require_relative "portless"
require_relative "routes"

module PortlessSwitch
  class Switcher
    def list
      hosts = routes.named_hosts
      return puts("no names yet: none points anywhere and no worktree is running") if hosts.empty?
      width = hosts.map(&:size).max
      hosts.each { puts "http://#{it.ljust(width)} -> #{routes.target_of(it) || '(not set)'}" }
    end

    def pick_and_switch(name)
      host = "#{name}.localhost"
      chosen = Picker.new(name, routes.worktrees_of(host), routes.target_of(host)).call
      point_at(name, chosen.url)
    end

    def point_at_worktree(name, worktree)
      host = "#{name}.localhost"
      route = routes.worktrees_of(host).find { it.worktree_name == worktree }
      raise Failure, "#{worktree} is not a running worktree of http://#{host}" unless route
      point_at(name, route.url)
    end

    def leave(name, worktree)
      host = "#{name}.localhost"
      stopped = "http://#{worktree}.#{host}"
      return unless routes.target_of(host) == stopped
      running = routes.running_worktrees_of(host, except_url: stopped)
      return point_at(name, running.max_by(&:registered_at).url) unless running.empty?
      Portless.remove(name)
      puts "http://#{host} -> (not set)"
    end

    private

    def routes = @routes ||= Routes.new

    def point_at(name, target)
      Portless.point(name, "80", "--upstream", target)
      puts "http://#{name}.localhost -> #{target}"
    end
  end
end
