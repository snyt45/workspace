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

  def diff_lines(range, file)
    out, err, status = Open3.capture3("git", "diff", "--no-color", "--no-ext-diff", "--no-textconv", "-U0", range, "--", ":(top)#{file}", chdir: @dir)
    return [nil, err.strip.lines.first.to_s.strip] unless status.success?

    changed = out.lines(chomp: true).drop_while { !it.start_with?("@@") }.grep(/\A[+-]/)
    return [nil, "changed, but the diff has no text lines (binary or mode change)"] if changed.empty? && !out.strip.empty?

    [changed, nil]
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
