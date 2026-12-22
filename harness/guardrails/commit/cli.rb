require_relative "../lib/git_command"
require_relative "../lib/result"
require_relative "git_folder"
require_relative "push"

module Commit
  class Cli
    USAGE = "hook - guardrails/commit の hook。gate を通らない git commit を止め、main への push は確認を出す"

    GATE_STEPS = "This repository commits through gate: open it with gate start, verify with gate check, commit with gate ok"

    def initialize(hook)
      @hook = hook
    end

    def call
      reason = commit_reason
      return Guardrails::Result.stop(reason) if reason

      question = push_question
      question ? Guardrails::Result.ask(question) : Guardrails::Result.none
    end

    private

    def commit_reason
      actions.select { it.kind == :commit }.each do |commit|
        folder = GitFolder.new(commit.dir)
        name = folder.open_gate_name
        return "while gate \"#{name}\" is open, do not git commit. When done, stop uncommitted and report the gate check result. gate ok commits after the user's ok" if name
        return GATE_STEPS if folder.gated?
      end
      nil
    end

    def push_question
      actions.select { it.kind == :push }.filter_map { Push.new(it).question }.first
    end

    def actions = @actions ||= GitCommand.new(tool_input[:command].to_s, cwd).actions

    def cwd = @hook[:cwd] || Dir.pwd

    def tool_input = @hook[:tool_input] || {}
  end
end
