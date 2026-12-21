require "json"
require_relative "../../tools/lib/plan"
require_relative "../../tools/gate/state"
require "open3"

module Commit
  class GitFolder
    GATE_FILE = ".gate"

    def initialize(dir)
      @dir = dir
    end

    def rev_parse(*args)
      return unless File.directory?(@dir)

      out, _, status = Open3.capture3("git", "rev-parse", *args, chdir: @dir)
      status.success? ? out.strip : nil
    end

    def open_gate_name
      file = gate_state_file
      state = Gate::State.new(file) if file
      Plan.read(state.plan["text"]).title if state&.open?
    end

    def gated?
      top = rev_parse("--show-toplevel")
      !top.nil? && File.exist?(File.join(top, GATE_FILE))
    end

    def count_commits(*range)
      out, _, status = Open3.capture3("git", "rev-list", "--count", *range, chdir: @dir)
      status.success? ? out.strip : "unknown"
    end

    private

    def gate_state_file
      git_dir = rev_parse("--absolute-git-dir")
      git_dir && File.join(git_dir, "gate.json")
    end
  end
end
