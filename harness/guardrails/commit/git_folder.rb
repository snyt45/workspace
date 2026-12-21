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

    def diff_lines(range, file)
      out, err, status = Open3.capture3("git", "diff", "--no-color", "--no-ext-diff", "--no-textconv", "-U0", range, "--", ":(top)#{file}", chdir: @dir)
      return [nil, err.strip.lines.first.to_s.strip] unless status.success?

      changed = out.lines(chomp: true).drop_while { !it.start_with?("@@") }.grep(/\A[+-]/)
      return [nil, "changed, but the diff has no text lines (binary or mode change)"] if changed.empty? && !out.strip.empty?

      [changed, nil]
    end

    private

    def gate_state_file
      git_dir = rev_parse("--absolute-git-dir")
      git_dir && File.join(git_dir, "gate.json")
    end
  end
end
