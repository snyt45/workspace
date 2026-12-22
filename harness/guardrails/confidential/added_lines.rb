require "open3"

module Confidential
  class AddedLines
    Line = Data.define(:file, :number, :text)

    DIFF_ARGS = { "staged" => ["--cached"], "tracked" => ["HEAD"] }.freeze

    def initialize(mode, targets, root, report)
      @mode = mode
      @targets = targets
      @root = root
      @report = report
    end

    def call
      @mode == "files" ? @targets.flat_map { file_lines(it) } : diff_lines
    end

    private

    def file_lines(file)
      File.read(file, encoding: "UTF-8").scrub.lines(chomp: true).each_with_index.map { |text, i| Line.new(file.delete_prefix("#{@root}/"), i + 1, text) }
    end

    def diff_lines
      file = nil
      number = 0
      diff.lines(chomp: true).filter_map do |line|
        case line
        when %r{\A\+\+\+ b/(.*)} then (file = Regexp.last_match(1)) && nil
        when /\A@@ -\S+ \+(\d+)/ then (number = Regexp.last_match(1).to_i - 1) && nil
        when /\A\+/ then Line.new(file, number += 1, line[1..])
        end
      end
    end

    def diff
      args = @mode == "range" ? ["log", "-p", "--format=", "--diff-merges=remerge", *@targets, "--no-color", "-U0", "--"] : ["diff", "--no-color", "-U0", *DIFF_ARGS.fetch(@mode, @targets)]
      out, err, status = Open3.capture3("git", "-C", @root, *args)
      @report.not_checked("git failed, so internal words were not checked (#{err.strip.lines.first.to_s.strip})") unless status.success?
      status.success? ? out.force_encoding(Encoding::UTF_8).scrub : ""
    end
  end
end
