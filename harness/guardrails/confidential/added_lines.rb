require "open3"
require_relative "../../tools/lib/added_lines"

module Confidential
  class AddedLines
    DIFF_ARGS = { "staged" => ["--cached"], "tracked" => ["HEAD"] }.freeze

    def initialize(mode, targets, root, report)
      @mode = mode
      @targets = targets
      @root = root
      @report = report
    end

    def call
      @mode == "files" ? @targets.flat_map { file_lines(it) } : ::AddedLines.in(diff)
    end

    private

    def file_lines(file)
      File.read(file, encoding: "UTF-8").scrub.lines(chomp: true).each_with_index.map { |text, i| ::AddedLines::Line.new(file.delete_prefix("#{@root}/"), i + 1, text) }
    end

    def diff
      args = @mode == "range" ? ["log", "-p", "--format=", "--diff-merges=remerge", *@targets, "--no-color", "-U0", "--"] : ["diff", "--no-color", "-U0", *DIFF_ARGS.fetch(@mode, @targets)]
      out, err, status = Open3.capture3("git", "-C", @root, *args)
      @report.not_checked("git failed, so internal words were not checked (#{err.strip.lines.first.to_s.strip})") unless status.success?
      status.success? ? out.force_encoding(Encoding::UTF_8).scrub : ""
    end
  end
end
