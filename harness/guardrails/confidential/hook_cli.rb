require_relative "../lib/git_command"
require_relative "../lib/result"
require_relative "action_scan"
require_relative "internal_words"

module Confidential
  class HookCli
    USAGE = <<~TEXT
      hook - guardrails/confidential の Claude Code PreToolUse hook（Bash）。git commit・git push・gh stack push/submit/sync の前に、confidential/scan で秘匿情報と社外秘を調べて止める。
      git commit  ステージした差分（-a のときは変えた追跡ファイル）
      git push    送るコミット（送る元からたどれて、送り先のリモートの追跡ブランチからたどれないコミット）
      gh stack push・submit・sync  今のスタックのブランチからたどれて、送り先のリモートの追跡ブランチからたどれないコミット
      commit・merge・switch など送る物を変える命令の後に、送る命令をつないだ時は、送る物を調べられないので、鍵の有無によらず止める

        調べ方（gitleaks・社内の語・公開かどうか）は scan が持つ。この hook は、Claude の形に直すだけ
        見つけたら、同じ操作を何回打っても止める。誤検知は、gitleaks の .gitleaksignore か行の gitleaks:allow、社外秘の語は行の #{InternalWords::ALLOW_MARK} で通す
        scan が調べなかった理由（gitleaks が無い・公開か分からない）は、止めずに通して、その旨を出す
    TEXT

    SECRET_ADVICE = "Unstage them and move the values to environment variables or a .gitignore'd file. If it is a real key, revoke it and issue a new one."
    WORD_ADVICE = "Reword them in general terms or drop them from the commit."
    FALSE_POSITIVE = "Retrying will not pass. For a false positive: secrets, add the finding to .gitleaksignore or put gitleaks:allow on the line; internal words, put #{InternalWords::ALLOW_MARK} on the line."

    SPLIT_ADVICE = "This check runs once, before the command, so it cannot see what the push will send. Run the push as a separate command."

    def initialize(hook)
      @hook = hook
      @notes = []
    end

    def call
      return Guardrails::Result.deny("stopped a push chained after a command that changes what it sends", SPLIT_ADVICE) if git_command.push_after_move?

      findings = git_command.actions.flat_map { ActionScan.new(it, @notes).call }
      return notes_result if findings.empty?

      block_result(findings)
    end

    private

    def git_command = @git_command ||= GitCommand.new(@hook.dig(:tool_input, :command).to_s, @hook[:cwd] || Dir.pwd)

    def notes_result
      return Guardrails::Result.none if @notes.empty?

      Guardrails::Result.notify(@notes.join(" / "))
    end

    def block_result(findings)
      Guardrails::Result.deny("stopped #{findings.size} finding(s)",
                              "#{reason_parts(findings).join("\n\n")}\n#{FALSE_POSITIVE}")
    end

    def reason_parts(findings)
      secrets, words = findings.partition { it.kind == "secret" }
      [
        (secret_part(secrets) unless secrets.empty?),
        (word_part(words) unless words.empty?)
      ].compact
    end

    def bullets(findings) = findings.map { "- #{it.text}" }.join("\n")

    def secret_part(secrets) = "Possible secrets (values not shown):\n#{bullets(secrets)}\n#{SECRET_ADVICE}"

    def word_part(words) = "Internal words in a public repository:\n#{bullets(words)}\n#{WORD_ADVICE}"
  end
end
