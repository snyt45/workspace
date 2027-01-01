require "json"
require_relative "result"

module Guardrails
  class HookCli
    PARTS = {
      "away" => ["../away/cli", "Away::Cli"],
      "command" => ["../command/cli", "Command::Cli"],
      "commit" => ["../commit/cli", "Commit::Cli"],
      "confidential" => ["../confidential/hook_cli", "Confidential::HookCli"],
      "reply" => ["../reply/cli", "Reply::Cli"]
    }.freeze

    USAGE_LINE = "usage: hook <part>: #{PARTS.keys.join(' ')}"
    STOPPED = 2
    FAILED = 1

    def initialize(args, input:)
      @args = args
      @input = input
    end

    def call
      name = @args.first
      return fail_with(USAGE_LINE) unless name

      part = part_class(name)
      return fail_with("unknown part: #{name}. #{USAGE_LINE}") unless part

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
      when :permission_deny
        emit(JSON.generate("hookSpecificOutput" => { "hookEventName" => "PermissionRequest", "decision" => { "behavior" => "deny", "message" => result.text } }))
      when :ask
        emit(JSON.generate(hookSpecificOutput: permission(name, "ask", result.text)))
      when :block
        emit(JSON.generate("systemMessage" => text(name, result), "decision" => "block", "reason" => "#{label(name)}#{result.reason}"))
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
