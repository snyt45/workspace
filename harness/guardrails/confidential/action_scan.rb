require "open3"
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

      @root ||= git("-C", @action.dir, "rev-parse", "--show-toplevel")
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

    def git(*args)
      out, _, status = Open3.capture3("git", *args)
      status.success? ? out.strip : nil
    end
  end
end
