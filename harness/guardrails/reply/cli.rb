require_relative "answer"
require_relative "evidence"
require_relative "report"

module Reply
  class Cli
    USAGE = "hook - guardrails/reply の hook。根拠の無い「確かめた」と、talk を使わない報告を差し戻す"

    def initialize(hook)
      @hook = hook
    end

    def call
      results, elapsed_ms = timed { [Evidence.new(reply, transcript).call, Report.new(reply, transcript).call] }
      verdicts, report = results
      Answer.new(verdicts:, report:, elapsed_ms:, stop_hook_active: @hook[:stop_hook_active]).call
    end

    private

    def reply = @hook[:last_assistant_message] || ""

    def transcript = @hook.fetch(:transcript_path)

    def timed
      started = now_ms
      result = yield
      [result, now_ms - started]
    end

    def now_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
  end
end
