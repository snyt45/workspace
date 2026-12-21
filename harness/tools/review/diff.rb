require "open3"
require_relative "failed"

module Review
  class Diff
    def initialize(base, gate_files)
      @base = base
      @files = gate_files&.split("\n")&.reject(&:empty?)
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

    private

    def render
      return "" if @files&.empty?
      [tracked, *untracked.map { added(it) }].join
    end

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
