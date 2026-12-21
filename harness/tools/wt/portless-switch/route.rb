module PortlessSwitch
  Route = Data.define(:hostname, :pid, :registered_at, :port, :upstream_host) do
    def self.from(json) = new(hostname: json["hostname"], pid: json["pid"], registered_at: json["registeredAt"], port: json["port"], upstream_host: json.dig("upstream", "host"))

    def alias? = pid == 0

    def url = "http://#{hostname}"

    # 例: a.api.localhost は、worktree "a" の "api.localhost"
    def worktree_of?(host) = hostname.split(".", 2).last == host

    def worktree_name = hostname.split(".", 2).first

    def target = upstream_host ? "http://#{upstream_host.delete_suffix(':80')}" : "http://localhost:#{port}"
  end
end
