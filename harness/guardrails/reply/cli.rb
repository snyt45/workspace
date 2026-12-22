require_relative "answer"
require_relative "evidence"
require_relative "nihongo_rules"

module Reply
  class Cli
    USAGE = "hook - guardrails/reply の hook。根拠の無い「確かめた」と、書き方の決まりから外れた返事を差し戻す"

    JAPANESE = /\p{Hiragana}/

    def initialize(hook)
      @hook = hook
    end

    def call
      verdicts, elapsed_ms = timed { Evidence.new(reply, @hook.fetch(:transcript_path)).call }
      Answer.new(verdicts:, flags:, elapsed_ms:, stop_hook_active: @hook[:stop_hook_active]).call
    end

    private

    def flags = reply.match?(JAPANESE) ? NihongoRules.new(reply).flags : []

    def reply = @hook[:last_assistant_message] || ""

    def timed
      started = now_ms
      result = yield
      [result, now_ms - started]
    end

    def now_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
  end
end
