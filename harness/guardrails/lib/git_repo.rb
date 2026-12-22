require "open3"

class GitRepo
  def initialize(dir)
    @dir = dir
  end

  def rev_parse(*args)
    return unless File.directory?(@dir)

    out, _, status = Open3.capture3("git", "rev-parse", *args, chdir: @dir)
    status.success? ? out.strip : nil
  end

  def count_commits(*range)
    out, _, status = Open3.capture3("git", "rev-list", "--count", *range, chdir: @dir)
    status.success? ? out.strip : "unknown"
  end

  def config(key)
    out, _, status = Open3.capture3("git", "config", "--get", key, chdir: @dir)
    out.strip if status.success?
  end

  def refnames(prefix)
    out, _, status = Open3.capture3("git", "for-each-ref", "--format=%(refname)", prefix, chdir: @dir)
    status.success? ? out.lines(chomp: true) : []
  end

  def matching_branches(remote)
    local = refnames("refs/heads")
    present = refnames("refs/remotes/#{remote}").map { it.delete_prefix("refs/remotes/#{remote}/") }
    local.select { |ref| present.include?(ref.delete_prefix("refs/heads/")) }
  end
end
