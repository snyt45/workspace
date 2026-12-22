require_relative "../lib/result"
require_relative "change"

module Comment
  class Cli
    USAGE = <<~TEXT
      hook - guardrails/comment の Claude Code PostToolUse hook（Edit|Write）。編集で足された行のコメントを知らせる。
      stdin の JSON から、編集で足された行を見る。コメントがあれば、止めずに
      {"systemMessage", "hookSpecificOutput": {"additionalContext"}} を出し、基本は消すことを Claude に伝える。

        shebang と道具への指示  知らせない（eslint、rubocop:、noqa など）
    TEXT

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
