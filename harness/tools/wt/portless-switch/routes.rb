require_relative "../../lib/failure"
require_relative "portless"
require_relative "route"

module PortlessSwitch
  class Routes
    def initialize
      @all = Portless.routes.map { Route.from(it) }
    end

    def find(host) = @all.find { it.hostname == host }

    def target_of(host) = find(host)&.target

    # 例: alias の api.localhost と、起動中の a.web.localhost → ["api.localhost", "web.localhost"]
    def named_hosts
      aliases, apps = @all.partition(&:alias?)
      parents = apps.map { it.hostname.split(".", 2).last }.select { it.include?(".") }
      (aliases.map(&:hostname) + parents).uniq.sort
    end

    def worktrees_of(host)
      worktrees = @all.select { it.worktree_of?(host) }.sort_by(&:hostname)
      raise Failure, "no running worktree of http://#{host}" if worktrees.empty?
      worktrees
    end

    def running_worktrees_of(host, except_url:) = @all.select { it.worktree_of?(host) && !it.alias? && it.url != except_url }
  end
end
