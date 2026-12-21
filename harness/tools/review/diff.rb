require "open3"
require_relative "failed"

module Review
  class Diff
    def initialize(base, gate_files)
      @base = base
      @files = gate_files&.split("\n")&.reject(&:empty?)
    end

    def text
      return "" if @files&.empty?
      [tracked, *untracked.map { added(it) }].join
    end

    private

    def scope = @files ? ["--", *@files] : []

    def tracked
      out, error, status = Open3.capture3("git", "diff", "--no-color", @base, *scope)
      raise Failed, "git diff failed: #{error.strip}" unless status.success?
      out
    end

    def untracked = Open3.capture3("git", "ls-files", "--others", "--exclude-standard", *scope).first.lines(chomp: true)

    def added(file) = Open3.capture3("git", "diff", "--no-color", "--no-index", "--", "/dev/null", file).first
  end
end
