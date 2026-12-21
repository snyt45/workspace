require_relative "failure"
require_relative "picker"
require_relative "portless"
require_relative "routes"

module PortlessSwitch
  class Switcher
    def list
      routes = Routes.new
      hosts = routes.named_hosts
      return puts("no names yet: none points anywhere and no worktree is running") if hosts.empty?
      width = hosts.map(&:size).max
      hosts.each { |host| puts "http://#{host.ljust(width)} -> #{routes.target_of(host) || '(not set)'}" }
    end

    def pick_and_switch(name)
      host = "#{name}.localhost"
      routes = Routes.new
      worktrees = routes.worktrees_of(host)
      chosen = Picker.new(name, worktrees, routes.target_of(host)).call
      point_at(name, chosen.url)
    end

    def point_at_worktree(name, worktree)
      host = "#{name}.localhost"
      route = Routes.new.worktrees_of(host).find { it.worktree_name == worktree }
      raise Failure, "#{worktree} is not a running worktree of http://#{host}" unless route
      point_at(name, route.url)
    end

    def leave(name, worktree)
      host = "#{name}.localhost"
      routes = Routes.new
      stopped = "http://#{worktree}.#{host}"
      return unless routes.target_of(host) == stopped
      running = routes.running_worktrees_of(host, except_url: stopped)
      return point_at(name, running.max_by(&:registered_at).url) unless running.empty?
      Portless.remove(name)
      puts "http://#{host} -> (not set)"
    end

    def point_at_url(name, url)
      return point_at(name, "http://localhost:#{url.port}", port: url.port) if url.host == "localhost"
      point_at(name, "http://#{url.host}:#{url.port}".delete_suffix(":80"))
    end

    private

    def point_at(name, target, port: nil)
      Portless.point(name, *(port ? [port.to_s] : ["80", "--upstream", target]))
      puts "http://#{name}.localhost -> #{target}"
    end
  end
end
