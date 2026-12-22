require_relative "../lib/git_command"
require_relative "../lib/result"
require_relative "git_folder"
require_relative "push"

module Commit
  class Cli
    USAGE = <<~TEXT
      hook - guardrails/commit の Claude Code PreToolUse hook（Bash）。git commit を止め、理由を stderr に出して exit 2。
      止めるのは、gate が開いている間と、リポジトリの一番上に .gate があるとき（gate が開いていなくても、gate start で開き、gate check、gate ok でコミットする）。
      git merge・git rebase・git cherry-pick は止めない。
      git push が origin の既定ブランチ（main）へ送るときは、止めずに、送るブランチとコミット数を添えて、ユーザーへの確認を出す（permissionDecision "ask"）。.gate の有無に関わらない。main 以外への push は、何も出さない。
      打つ命令が git commit かは、引用符と heredoc の本文を除いて見る（echo "git commit" は止めない）。git -C <別のリポジトリ> commit は、その先のリポジトリを見る。
      gate が開いている印は、そのリポジトリの .git/gate.json（worktree ならその worktree の git フォルダ）。コミットは gate ok だけがする。
    TEXT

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
