require_relative "../../tools/lib/repo"
require_relative "../lib/git_command"
require_relative "../lib/push"
require_relative "scan"
require_relative "stack_link"
require_relative "stack_push"

module Confidential
  class ActionScan
    def initialize(action, notes)
      @action = action
      @notes = notes
      @reports = []
    end

    def call
      return [] unless root

      GitCommand::PUSHES.include?(@action.kind) ? scan_push : scan_commit
    end

    def unchecked_push = GitCommand::PUSHES.include?(@action.kind) ? @reports.flat_map(&:unchecked) : []

    private

    def root = @root ||= Repo.at(@action.dir)&.dir

    def scan_push
      range = reader.new(@action).range
      range ? scan("range", *range) : []
    end

    def reader
      case @action.kind
      when :stack_push then StackPush
      when :stack_link then StackLink
      else Push
      end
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
      @reports << report
      report.findings
    end
  end
end
