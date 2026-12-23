require_relative "../lib/git_command"
require_relative "../lib/result"
require_relative "action_scan"

module Confidential
  class HookCli
    USAGE = "hook - guardrails/confidential の hook。秘密情報か社内の語がある commit・push・gh stack の送信を止める"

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

      Guardrails::Result.notify(@notes.uniq.join(" / "))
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
