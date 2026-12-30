require_relative "../lib/git_command"
require_relative "../lib/result"
require_relative "../../tools/gate/work"
require_relative "approved_push"
require_relative "push_question"

module Commit
  class Cli
    USAGE = "hook - guardrails/commit の hook。gate を通らない git commit を止め、main への push は確認を出す"

    GATE_STEPS = "This repository commits through gate: review the plan with gate plan, open it with gate start, verify with gate check, commit with gate ok"

    def initialize(hook)
      @hook = hook
    end

    def call
      reason = commit_reason
      return Guardrails::Result.stop(reason) if reason

      question = combined_question
      question ? Guardrails::Result.ask(question) : Guardrails::Result.none
    end

    private

    def combined_question
      parts = [push_question, approved_question].compact
      parts.empty? ? nil : parts.join("\n")
    end

    def approved_question
      questions = actions.select { GitCommand::SENDING.include?(it.kind) }.filter_map { ApprovedPush.new(it).question }
      questions.join("\n") unless questions.empty?
    end

    def commit_reason
      actions.select { it.kind == :commit }.each do |commit|
        repo = Repo.at(commit.dir) or next
        work = Gate::Work.new(repo.dir)
        return "while gate \"#{work.plan.title}\" is open, do not git commit. When done, stop uncommitted and report the gate check result to the lead. The lead commits with gate ok" if work.open?
        return GATE_STEPS if Gate::Dotgate.in?(repo.dir)
      end
      nil
    end

    def push_question
      actions.select { it.kind == :push }.filter_map { PushQuestion.new(it).question }.first
    end

    def actions = @actions ||= GitCommand.new(tool_input[:command].to_s, cwd).actions

    def cwd = @hook[:cwd] || Dir.pwd

    def tool_input = @hook[:tool_input] || {}
  end
end
