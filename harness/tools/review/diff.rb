require "open3"
require "tmpdir"
require_relative "failed"

module Review
  class Diff
    def initialize(base, gate_files, from_tree: false)
      @base = base
      @files = gate_files&.split("\n")&.reject(&:empty?)
      @from_tree = from_tree
    end

    def text
      @text ||= render
    end

    # 理由: 差分が大きいと、1回の AI の呼び出しが読む量と書く量が増えて、時間内に終わらない。ファイル単位で分けて、並列に読ませる
    def chunks(limit)
      grouped = text.scrub.split(/^(?=diff --git )/).each_with_object([]) do |file, groups|
        groups.last && groups.last.bytesize + file.bytesize <= limit ? groups.last << file : groups << +file
      end
      grouped.empty? ? [""] : grouped
    end

    def added_lines
      @added_lines ||= parse_added(text)
    end

    private

    def render
      return "" if @files&.empty?
      return from_tree if @from_tree
      [tracked, *untracked.map { added(it) }].join
    end

    def scope = @files ? ["--", *@files] : []

    def tracked
      out, error, status = Open3.capture3("git", "-c", "core.quotePath=false", "diff", "--no-color", @base, *scope)
      raise Failed, "git diff failed: #{error.strip}" unless status.success?
      out
    end

    def untracked = Open3.capture3("git", "ls-files", "--others", "--exclude-standard", *scope).first.lines(chomp: true)

    def added(file) = Open3.capture3("git", "-c", "core.quotePath=false", "diff", "--no-color", "--no-index", "--", "/dev/null", file).first

    def from_tree
      Dir.mktmpdir("review-tree") do |dir|
        env = { "GIT_INDEX_FILE" => File.join(dir, "index") }
        git("read-tree", @base, env:)
        paths = (@files || changed_paths).uniq
        existing, missing = paths.partition { |path| present?(path) }
        git("add", "-A", "--", *existing, env:) unless existing.empty?
        git("update-index", "--force-remove", "--", *missing, env:) unless missing.empty?
        git("-c", "core.quotePath=false", "diff", "--cached", "--no-color", "--no-renames", @base, env:)
      end
    end

    def changed_paths
      git("status", "--porcelain", "-z", "--no-renames", "--untracked-files=all").split("\0").reject(&:empty?).map { it[3..] }
    end

    def present?(path)
      !under_link?(path) && (File.file?(path) || File.symlink?(path))
    end

    def under_link?(path)
      parent = File.dirname(path)
      parent != "." && (File.symlink?(parent) || under_link?(parent))
    end

    def git(*args, env: {})
      out, error, status = Open3.capture3(env, "git", *args)
      raise Failed, "git #{args.first} failed: #{error.strip}" unless status.success?
      out
    end

    def parse_added(diff)
      found = Hash.new { |hash, file| hash[file] = {} }
      file = line = nil
      hunk = false
      diff.scrub.each_line(chomp: true) do |row|
        if row.start_with?("diff --git ")
          file = line = nil
          hunk = false
        elsif !hunk && row.start_with?("+++ ")
          path = row.delete_prefix("+++ ").sub(/\t\z/, "")
          file = path == "/dev/null" ? nil : path.delete_prefix("b/")
        elsif (match = row.match(/\A@@ -\d+(?:,\d+)? \+(\d+)/))
          hunk = true
          line = match[1].to_i
        elsif file && line && hunk && row.start_with?("+")
          found[file][line] = row.delete_prefix("+")
          line += 1
        elsif file && line && hunk && row.start_with?(" ")
          line += 1
        end
      end
      found
    end
  end
end
