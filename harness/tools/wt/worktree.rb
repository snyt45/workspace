require_relative "git"
require_relative "port"

module Wt
  class Worktree < Data.define(:path, :branch)
    def self.folder_name_for(branch) = branch.gsub(/[^A-Za-z0-9._-]+/, "-").gsub(/\A-+|-+\z/, "")

    def url_name = File.basename(path).downcase.gsub(/[^a-z0-9]/, "-")[0, 24]
    # 例: local=http://localhost:22000 と db=localhost:20000 → [22000, 20000]
    def local_ports = ports_by_key.map(&:last)

    def ports_by_key
      info.flat_map { |key, value| value.scan(/localhost:(\d+)/).flatten.map { [key, it.to_i] } }
    end

    # 例: { "state" => "partial", "down" => ["redis=localhost:21000"] }
    def server_state
      ports = ports_by_key
      return {} if ports.empty?
      down = ports.reject { |_, port| Port.listening?(port) }
      return { "state" => "running" } if down.empty?
      return { "state" => "stopped" } if down.size == ports.size
      { "state" => "partial", "down" => down.map { |key, port| "#{key}=localhost:#{port}" } }
    end

    def uncommitted_changes? = !Git.output(path, "status", "--porcelain").to_s.empty?
    def log_file = File.join(admin_folder, "wt.log")
    def log_lines = File.exist?(log_file) ? File.readlines(log_file, chomp: true) : []

    def add_info(pairs) = File.write(info_file, pairs.map { "#{it}\n" }.join, mode: "a")

    def info
      return {} unless File.exist?(info_file)
      File.readlines(info_file, chomp: true).select { it.include?("=") }.to_h { it.split("=", 2) }
    end

    private

    def info_file = File.join(admin_folder, "wt-info")

    # 例: ~/work/repo/.git/worktrees/feat-x
    def admin_folder = Git.output(path, "rev-parse", "--absolute-git-dir")
  end
end
