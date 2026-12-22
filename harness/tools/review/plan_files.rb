require "open3"
require_relative "../lib/plan"

module Review
  class PlanFiles
    MAX_LISTED = 100

    def initialize(plan_text)
      @globs = Array(Plan.read(plan_text).scope).grep(String)
    end

    def call
      return "" if @globs.empty? || !top
      "\n## 範囲に当たるファイル\n\n#{@globs.map { section(it) }.join}"
    end

    private

    def section(glob)
      found = files.select { Plan.matches?(glob, it) }
      return "- #{glob}: 当たるファイルはまだ無い\n" if found.empty?
      rest = found.size - MAX_LISTED
      lines = found.first(MAX_LISTED).map { "  - #{it}\n" }.join
      "- #{glob}:\n#{lines}#{"  - ほか #{rest} 件（Glob で探す）\n" if rest.positive?}"
    end

    def files = @files ||= (ls_files + ls_files("--others", "--exclude-standard")).uniq.sort

    def ls_files(*options) = git("-C", top, "ls-files", "-z", *options).to_s.split("\0")

    def top = @top ||= git("rev-parse", "--show-toplevel")&.strip

    def git(*args)
      out, _, status = Open3.capture3("git", *args)
      out.force_encoding("UTF-8").scrub if status.success?
    end
  end
end
