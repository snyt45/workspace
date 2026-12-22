require_relative "../lib/git_repo"
require_relative "../../tools/lib/plan"
require_relative "../../tools/gate/state"

module Commit
  class GitFolder < GitRepo
    GATE_FILE = ".gate"

    def open_gate_name
      file = gate_state_file
      state = Gate::State.new(file) if file
      Plan.read(state.plan["text"]).title if state&.open?
    end

    def gated?
      top = rev_parse("--show-toplevel")
      !top.nil? && File.exist?(File.join(top, GATE_FILE))
    end

    private

    def gate_state_file
      git_dir = rev_parse("--absolute-git-dir")
      git_dir && File.join(git_dir, "gate.json")
    end
  end
end
