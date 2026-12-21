require "json"
require_relative "../lib/git_command"
require_relative "../lib/questioned"
require_relative "action_scan"

module Confidential
  class HookCli
    USAGE = <<~TEXT
      hook - guardrails/confidential の Claude Code PreToolUse hook（Bash）。git commit・git push の前に、同じフォルダの scan で秘匿情報と社外秘を調べて止める。
      git commit  ステージした差分（-a のときは変えた追跡ファイル）
      git push    送るコミット（上流との差。上流が無ければ origin の既定ブランチとの差）

        調べ方（gitleaks・社内の語・公開かどうか）は scan が持つ。この hook は、Claude の形に直すだけ
        見つけたら止める。同じセッションの同じ指摘は、1回目だけ止めて2回目は通す
        scan が調べなかった理由（gitleaks が無い・公開か分からない）は、止めずに通して、その旨を出す
    TEXT

    HOOK_LABEL = "【guardrails/confidential】"
    SECRET_ADVICE = "Unstage them and move the values to environment variables or a .gitignore'd file. If it is a real key, revoke it and issue a new one."
    WORD_ADVICE = "Reword them in general terms or drop them from the commit."
    FALSE_POSITIVE = "If you have checked that it is a false positive, run the same operation again (the second time passes)."

    def initialize(args, input:)
      @args = args
      @input = input
      @notes = []
    end

    def call
      return show_usage if usage_asked?
      findings = actions.flat_map { ActionScan.new(it, @notes).call }
      return say_notes if fresh(findings).empty?

      block(findings)
    rescue => e
      warn "confidential/hook: #{e.message}"
      1
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts(USAGE)
      0
    end

    def actions = GitCommand.new(hook.dig("tool_input", "command").to_s, hook["cwd"] || Dir.pwd).actions

    def hook = @hook ||= JSON.parse(@input.read.force_encoding(Encoding::UTF_8))

    def fresh(findings) = Questioned.new("confidential", hook["session_id"]).first_time(findings.map(&:key))

    def say_notes
      puts JSON.generate("systemMessage" => "#{HOOK_LABEL}#{@notes.join(' / ')}") unless @notes.empty?
      0
    end

    def block(findings)
      puts JSON.generate(
        "systemMessage" => "#{HOOK_LABEL}stopped #{findings.size} finding(s)",
        "hookSpecificOutput" => {
          "hookEventName" => "PreToolUse",
          "permissionDecision" => "deny",
          "permissionDecisionReason" => "#{HOOK_LABEL}#{reason_parts(findings).join("\n\n")}\n#{FALSE_POSITIVE}"
        }
      )
      0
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
