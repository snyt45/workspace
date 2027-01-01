require_relative "../lib/git_command"
require_relative "../lib/result"
require_relative "../../tools/gate/label"
require_relative "../../tools/gate/work"
require_relative "approved_push"
require_relative "stack_overwrite"

module Commit
  class Cli
    GATE_STEPS = "This repository commits through gate: review the plan with gate plan, open it with gate start, verify with gate check, commit with gate ok"

    def initialize(hook)
      @hook = hook
    end

    def call
      reason = worker_reason || commit_reason
      return Guardrails::Result.stop(reason) if reason

      question = questions
      question ? Guardrails::Result.ask(question) : Guardrails::Result.none
    end

    private

    def worker_reason
      return unless actions.any? { GitCommand::SENDING.include?(it.kind) }
      return "workers do not push or open pull requests; stop and report to the lead" if Gate::WorkerTerminal.new.worker!
    rescue Gate::WorkerTerminal::Unreadable => e
      "could not read the terminal label (#{e.message}); stop and report to the lead"
    end

    def questions
      answers = sending_actions.flat_map { [ApprovedPush.new(it).question, StackOverwrite.new(it).question] }.compact
      answers.join("\n") unless answers.empty?
    end

    def sending_actions = actions.select { GitCommand::SENDING.include?(it.kind) }

    def commit_reason
      actions.select { it.kind == :commit }.each do |commit|
        repo = Repo.at(commit.dir) or next
        work = Gate::Work.new(repo.dir)
        return "while gate \"#{work.plan.title}\" is open, do not git commit. When done, stop uncommitted and report the gate check result to the lead. The lead commits with gate ok" if work.open?
        return GATE_STEPS if Gate::Dotgate.in?(repo.dir)
      end
      nil
    end

    def actions = @actions ||= GitCommand.new(tool_input[:command].to_s, cwd).actions

    def cwd = @hook[:cwd] || Dir.pwd

    def tool_input = @hook[:tool_input] || {}
  end
end
