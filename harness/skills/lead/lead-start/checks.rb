require "open3"

module LeadStart
  module Checks
    module_function

    def plans
      root, problem = run("git", "rev-parse", "--show-toplevel")
      return [[problem], false] if problem
      dir = File.join(root, "docs/plans")
      return [["計画の一覧は無い"], true] unless File.directory?(dir)
      lines = Dir[File.join(dir, "*.md")].sort.flat_map do |file|
        remaining = File.readlines(file, chomp: true).grep(/\A- \[ \]/)
        remaining.empty? ? [] : [file.delete_prefix("#{root}/"), *remaining.map { it[0, 200] }]
      end
      [lines, true]
    end

    def unpushed
      _, problem = run("git", "rev-parse", "--git-dir")
      return [[problem], false] if problem
      _, missing = run("git", "rev-parse", "--verify", "--quiet", "origin/main")
      return [["origin の main が無い"], true] if missing
      out, problem = run("git", "log", "origin/main..main", "--oneline")
      problem ? [[problem], false] : [out.lines(chomp: true), true]
    end

    def worktrees
      out, problem = run("git", "worktree", "list")
      problem ? [[problem], false] : [out.lines(chomp: true).drop(1), true]
    end

    def usage
      out, problem = run(File.join(Dir.home, ".claude/statusline.rb"), "usage")
      problem ? [[problem], false] : [out.lines(chomp: true), true]
    end

    def run(*command)
      out, err, status = Open3.capture3(*command)
      return [out.strip, nil] if status.success?
      [nil, err.to_s.lines.map(&:strip).find { !it.empty? } || "exit #{status.exitstatus}"]
    rescue SystemCallError => e
      [nil, e.message]
    end
  end
end
