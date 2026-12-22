require_relative "../lib/result"
require_relative "change"

module Comment
  class Cli
    USAGE = "hook - guardrails/comment の hook。編集で足されたコメントを知らせる"

    ADVICE = "This is a notice, not a block. Delete these comments by default. Keep one only when the user approves it."

    def initialize(hook)
      @hook = hook
    end

    def call
      change = Change.from_hook(@hook)
      lines = change.added_comments.reject { AddedComments::TOOL_DIRECTIVE.match?(it.body) }.map(&:line)
      return Guardrails::Result.none if lines.empty?

      Guardrails::Result.context(
        "#{lines.size} added comment line(s)",
        "#{change.path}: comments added:\n#{lines.map { "- #{it}" }.join("\n")}\n#{ADVICE}"
      )
    end
  end
end
