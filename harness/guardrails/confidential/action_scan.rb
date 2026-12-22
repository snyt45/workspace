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
      scan_args ? scan(scan_args) : []
    end

    private

    def root
      return unless File.directory?(@action.dir)

      @root ||= Repo.at(@action.dir)&.dir
    end

    def scan_args
      return [@action.all ? "tracked" : "staged"] unless GitCommand::PUSHES.include?(@action.kind)

      range = @action.kind == :stack_push ? StackPush.new(@action).range : Push.new(@action).range
      ["range", *range] if range
    end

    def scan(args)
      report = Scan.new(root).call(*args)
      @notes.concat(report.notes)
      report.findings
    end
  end
end
