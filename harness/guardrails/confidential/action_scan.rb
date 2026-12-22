require "json"
require "open3"
require_relative "../lib/git_command"
require_relative "../lib/push"
require_relative "../lib/stack_push"
require_relative "report"

module Confidential
  class ActionScan
    SCAN = File.join(__dir__, "scan")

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
      out, err, = Open3.capture3(SCAN, *args, chdir: root)
      @notes.concat(err.lines(chomp: true).reject(&:empty?))
      out.lines.map { JSON.parse(it) }.map { Report::Finding.new(it["kind"], it["key"], it["text"]) }
    end

    def git(*args)
      out, _, status = Open3.capture3("git", *args)
      status.success? ? out.strip : nil
    end
  end
end
