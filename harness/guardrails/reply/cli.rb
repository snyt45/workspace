require_relative "answer"
require_relative "report"

module Reply
  class Cli
    def initialize(hook)
      @hook = hook
    end

    def call
      report = Report.new(reply, transcript).call
      Answer.new(report:, stop_hook_active: @hook[:stop_hook_active]).call
    end

    private

    def reply = @hook[:last_assistant_message] || ""

    def transcript = @hook.fetch(:transcript_path)
  end
end
