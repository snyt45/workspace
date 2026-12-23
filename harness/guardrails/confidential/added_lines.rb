require_relative "../../tools/lib/added_lines"
require_relative "../../tools/lib/repo"

module Confidential
  class AddedLines
    DIFF_ARGS = { "staged" => ["--cached"], "tracked" => ["HEAD"] }.freeze
    GIT_FIX = "Make the git command succeed (check the error above), then push again."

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
      args = @mode == "range" ? ["log", "-p", "--format=", "--diff-merges=remerge", *@targets, "--no-color", "-U0", "--"] : ["diff", "--no-color", "-U0", *DIFF_ARGS.fetch(@mode)]
      Repo.new(@root).git(*args)
    rescue Repo::Failed => e
      @report.not_checked("git failed, so internal words were not checked (#{e.reason})", GIT_FIX)
      ""
    rescue SystemCallError => e
      @report.not_checked("git failed, so internal words were not checked (#{e.message.lines.first.to_s.strip})", GIT_FIX)
      ""
    end
  end
end
