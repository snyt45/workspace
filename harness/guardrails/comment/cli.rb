require "json"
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

    HOOK_LABEL = "【guardrails/comment】"
    FIX_FIRST = "Before fixing, write one line: \"（guardrails/comment の指摘で直す）\"."

    def initialize(args, input:)
      @args = args
      @input = input
    end

    def call
      return show_usage if usage_asked?
      findings = Findings.new(change).call
      send_back(findings) unless findings.empty?
      0
    rescue => e
      warn "comment/hook: #{e.message}"
      1
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts(USAGE)
      0
    end

    def change
      Change.from_hook(JSON.parse(@input.read.force_encoding(Encoding::UTF_8), symbolize_names: true))
    end

    def send_back(findings)
      puts JSON.generate(
        "systemMessage" => "#{HOOK_LABEL}#{findings.sum { it.lines.size }} added comment line(s) sent back",
        "decision" => "block",
        "reason" => HOOK_LABEL + findings.map(&:message).join("\n\n") + "\n" + FIX_FIRST
      )
    end
  end
end
