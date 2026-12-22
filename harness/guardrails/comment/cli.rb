require_relative "../lib/result"
require_relative "change"
require_relative "findings"

module Comment
  class Cli
    USAGE = <<~TEXT
      hook - guardrails/comment の Claude Code PostToolUse hook（Edit|Write）。編集で足された行のコメントを差し戻す。
      stdin の JSON から、編集で足された行を見る。コメントがあれば
      {"systemMessage", "decision": "block", "reason"} を出し、Claude に消させる。

        「理由:」「例:」で始まるコメント  同じセッションの同じファイルの同じ行につき、1回目だけ差し戻す
        shebang と道具への指示            通す（eslint、rubocop:、noqa など）
    TEXT

    FIX_FIRST = "Before fixing, write one line: \"（guardrails/comment の指摘で直す）\"."

    def initialize(hook)
      @hook = hook
    end

    def call
      findings = Findings.new(Change.from_hook(@hook)).call
      return Guardrails::Result.none if findings.empty?

      Guardrails::Result.block(
        "#{findings.sum { it.lines.size }} added comment line(s) sent back",
        findings.map(&:message).join("\n\n") + "\n" + FIX_FIRST
      )
    end
  end
end
