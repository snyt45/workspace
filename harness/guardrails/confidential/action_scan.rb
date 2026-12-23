require_relative "../../tools/lib/repo"
require_relative "../lib/git_command"
require_relative "../lib/push"
require_relative "../lib/stack_push"
require_relative "scan"

module Confidential
  class ActionScan
    def initialize(action, notes)
      @action = action
      @notes = notes
    end

    def call
      return [] unless root

      GitCommand::PUSHES.include?(@action.kind) ? scan_push : scan_commit
    end

    private

    def root
      return unless File.directory?(@action.dir)

      @root ||= Repo.at(@action.dir)&.dir
    end

    def scan_push
      range = @action.kind == :stack_push ? StackPush.new(@action).range : Push.new(@action).range
      range ? scan("range", *range) : []
    end

    def scan_commit
      found = scan("staged")
      found += scan("tracked") if Repo.new(root).try("rev-parse", "--verify", "-q", "HEAD")
      found += scan_untracked if @action.added
      found.uniq(&:text)
    end

    def scan_untracked
      files = Repo.new(root).git("ls-files", "--others", "--exclude-standard", "-z").split("\0")
      files.empty? ? [] : scan("files", *files.map { File.join(root, it) })
    end

    def scan(*args)
      report = Scan.new(root).call(*args)
      @notes.concat(report.notes)
      report.findings
    end
  end
end
