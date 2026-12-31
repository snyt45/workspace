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
    SECRET_UNCHECKED_ADVICE = "Make gitleaks succeed (install it with `mise use -g gitleaks` if it is missing), then push again."

    def initialize(hook)
      @hook = hook
      @notes = []
    end

    def call
      return Guardrails::Result.deny("stopped a push chained after a command that changes what it sends", SPLIT_ADVICE) if git_command.push_after_move?

      scans = git_command.actions.map { ActionScan.new(it, @notes) }
      findings = scans.flat_map(&:call)
      unchecked = scans.flat_map(&:unchecked_push).uniq
      return block_result(findings) unless findings.empty?
      return block_unchecked(unchecked) unless unchecked.empty?

      notes_result
    end

    private

    def git_command = @git_command ||= GitCommand.new(@hook.dig(:tool_input, :command).to_s, @hook[:cwd] || Dir.pwd)

    def notes_result = @notes.empty? ? Guardrails::Result.none : Guardrails::Result.notify(@notes.uniq.join(" / "))

    def block_unchecked(entries)
      notes = bullets(entries.map(&:note).uniq)
      advice = entries.map { it.fix || SECRET_UNCHECKED_ADVICE }.uniq.join("\n")
      Guardrails::Result.deny("stopped a push that was not checked",
                              "The push was stopped because not everything could be checked:\n#{notes}\n#{advice}")
    end

    def block_result(findings)
      secrets, words = findings.partition { it.kind == "secret" }
      parts = [part("Possible secrets (values not shown)", secrets.map(&:text), SECRET_ADVICE),
               part("Internal words in a public repository", words.map(&:text), WORD_ADVICE)].compact
      Guardrails::Result.deny("stopped #{findings.size} finding(s)", "#{parts.join("\n\n")}\n#{FALSE_POSITIVE}")
    end

    def part(title, texts, advice) = texts.empty? ? nil : "#{title}:\n#{bullets(texts)}\n#{advice}"

    def bullets(lines) = lines.map { "- #{it}" }.join("\n")
  end
end
