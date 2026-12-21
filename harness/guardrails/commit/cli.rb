require "json"
require_relative "../lib/git_command"
require_relative "dot_git"
require_relative "git_folder"
require_relative "push"

module Commit
  class Cli
    USAGE = <<~TEXT
      hook - guardrails/commit の Claude Code PreToolUse hook（Bash・Edit・Write・NotebookEdit）。git commit を止め、理由を stderr に出して exit 2。
      止めるのは、gate が開いている間と、リポジトリの一番上に .gate があるとき（gate が開いていなくても、gate start で開き、gate check、gate ok でコミットする）。
      git merge・git rebase・git cherry-pick は止めない。
      git push が origin の既定ブランチ（main）へ送るときは、止めずに、送るブランチとコミット数を添えて、ユーザーへの確認を出す（permissionDecision "ask"）。.gate の有無に関わらない。main 以外への push は、何も出さない。
      送る範囲に harness/parts.yml の変更があるときは、確認の文に、変わった行（git diff の + と - の行）を足す。20行を超えたら先頭の20行と残りの数だけ出す。--all と --mirror は、手元の main の送る変更を見る。差を読めなかったら、読めなかったと文に出す。
      打つ命令が git commit かは、引用符と heredoc の本文を除いて見る（echo "git commit" は止めない）。git -C <別のリポジトリ> commit は、その先のリポジトリを見る。
      Edit・Write・NotebookEdit で書き換える先が .git の中で、そのリポジトリ（worktree ならその worktree）の一番上に .gate があるときも止める（gate.json を手で書き換えて gate を回避させない）。リンクは、リンク先の本物の場所で見る。.gate が無いリポジトリと、.git の外のファイルは止めない。
      gate が開いている印は、そのリポジトリの .git/gate.json（worktree ならその worktree の git フォルダ）。コミットは gate ok だけがする。
    TEXT

    HOOK_LABEL = "【guardrails/commit】"
    STOPPED = 2
    GATE_STEPS = "This repository commits through gate: open it with gate start, verify with gate check, commit with gate ok"

    def initialize(args, input:)
      @args = args
      @input = input
    end

    def call
      return show_usage if usage_asked?
      reason = stop_reason
      return stop(reason) if reason

      ask_before_push
      0
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts(USAGE)
      0
    end

    def stop_reason
      dot_git_reason || commit_reason
    end

    def dot_git_reason
      written = tool_input["file_path"] || tool_input["notebook_path"]
      DotGit.new(written, cwd).stop_reason if written
    end

    def commit_reason
      actions.select { it.kind == :commit }.each do |commit|
        folder = GitFolder.new(commit.dir)
        name = folder.open_gate_name
        return "while gate \"#{name}\" is open, do not git commit. When done, stop uncommitted and report the gate check result. gate ok commits after the user's ok" if name
        return GATE_STEPS if folder.gated?
      end
      nil
    end

    def ask_before_push
      question = actions.select { it.kind == :push }.filter_map { Push.new(it).question }.first
      puts(ask_json(question)) if question
    end

    def ask_json(question)
      { hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: "#{HOOK_LABEL}#{question}" } }.to_json
    end

    def stop(reason)
      warn "#{HOOK_LABEL}#{reason}"
      STOPPED
    end

    def actions = @actions ||= GitCommand.new(tool_input["command"].to_s, cwd).actions

    def cwd = hook["cwd"] || Dir.pwd

    def tool_input = hook["tool_input"] || {}

    def hook = @hook ||= JSON.parse(@input.read)
  end
end
