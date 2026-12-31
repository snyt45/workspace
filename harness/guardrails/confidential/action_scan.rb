require_relative "../../tools/lib/repo"
require_relative "../lib/git_command"
require_relative "../lib/push_range"
require_relative "scan"

module Confidential
  class ActionScan
    def initialize(action, notes)
      @action = action
      @notes = notes
      @reports = []
    end

    def call
      return [] unless root
      return scan_push if pushing?
      return scan_commit if @action.kind == :commit

      []
    end

    def unchecked_push = pushing? ? @reports.flat_map(&:unchecked) : []

    private

    def pushing? = GitCommand::PUSHES.include?(@action.kind)

    def root = @root ||= Repo.at(@action.dir)&.dir
    def repo = @repo ||= Repo.new(root)

    def scan_push
      range = PushRange.new(@action).range
      range ? scan("range", *range) : []
    end

    def scan_commit
      found = scan("staged")
      found += scan("tracked") if repo.try("rev-parse", "--verify", "-q", "HEAD")
      found += scan_untracked if @action.added
      found.uniq(&:text)
    end

    def scan_untracked
      files = repo.git("ls-files", "--others", "--exclude-standard", "-z").split("\0")
      files.empty? ? [] : scan("files", *files.map { File.join(root, it) })
    end

    def scan(*args)
      report = Scan.new(root).call(*args)
      @notes.concat(report.notes)
      @reports << report
      report.findings
    end
  end
end
