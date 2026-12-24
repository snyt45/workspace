require "json"
require_relative "result"

module Guardrails
  class HookCli
    PARTS = {
      "command" => ["../command/cli", "Command::Cli"],
      "commit" => ["../commit/cli", "Commit::Cli"],
      "comment" => ["../comment/cli", "Comment::Cli"],
      "confidential" => ["../confidential/hook_cli", "Confidential::HookCli"],
      "reply" => ["../reply/cli", "Reply::Cli"],
      "read-before-write" => ["../read-before-write/cli", "ReadBeforeWrite::Cli"],
      "report-files" => ["../report-files/cli", "ReportFiles::Cli"]
    }.freeze

    USAGE = <<~TEXT
      hook - guardrails の Claude Code hook の入口。部品の名前を付けて呼ぶ。
      usage: hook <部品> [--help]
      部品: #{PARTS.keys.join(' ')}
    TEXT

    HELP_FLAGS = %w[-h --help].freeze
    STOPPED = 2
    FAILED = 1

    def initialize(args, input:)
      @args = args
      @input = input
    end

    def call
      return emit(USAGE) if HELP_FLAGS.include?(@args.first)
      name, *part_args = @args
      return fail_with("usage: hook <part> (hook --help)") unless name

      part = part_class(name)
      return fail_with("unknown part: #{name} (hook --help)") unless part
      return emit(part::USAGE) if HELP_FLAGS.include?(part_args.first)

      run(name, part)
    rescue ScriptError, StandardError => e
      warn "#{name}/hook: #{e.message}"
      STOPS_THE_CALL.include?(name) ? STOPPED : FAILED
    end

    private

    def part_class(name)
      path, const = PARTS[name]
      return unless path
      require_relative path
      Object.const_get(const)
    end

    def fail_with(message) = (warn("hook: #{message}"); 1)

    def run(name, part)
      hook = JSON.parse(@input.read.force_encoding(Encoding::UTF_8), symbolize_names: true)
      finish(name, part.new(hook).call)
    end

    def finish(name, result)
      case result.kind
      when :stop
        warn "#{label(name)}#{result.text}"
        STOPPED
      when :deny
        emit(JSON.generate("systemMessage" => text(name, result), "hookSpecificOutput" => permission(name, "deny", result.reason)))
      when :ask
        emit(JSON.generate(hookSpecificOutput: permission(name, "ask", result.text)))
      when :block
        emit(JSON.generate("systemMessage" => text(name, result), "decision" => "block", "reason" => "#{label(name)}#{result.reason}"))
      when :context
        emit(JSON.generate("systemMessage" => text(name, result), "hookSpecificOutput" => { "hookEventName" => "PostToolUse", "additionalContext" => "#{label(name)}#{result.reason}" }))
      when :notify
        emit(JSON.generate("systemMessage" => text(name, result)))
      when :none
        0
      end
    end

    def text(name, result) = "#{label(name)}#{result.text}"

    def permission(name, decision, reason)
      { "hookEventName" => "PreToolUse", "permissionDecision" => decision, "permissionDecisionReason" => "#{label(name)}#{reason}" }
    end

    def label(name) = "【guardrails/#{name}】"

    def emit(text) = (puts(text); 0)
  end
end
