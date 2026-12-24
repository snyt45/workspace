require_relative "../lib/result"
require_relative "paths"
require_relative "send"

module ReportFiles
  class Cli
    USAGE = "hook - guardrails/report-files の hook。完了の報告に書いた無いファイルのパスを、hc send の前に止める"

    def initialize(hook)
      @hook = hook
    end

    def call
      missing = missing_paths
      return Guardrails::Result.none if missing.empty?

      Guardrails::Result.stop(reason(missing))
    end

    private

    def missing_paths
      messages = Send.new(command).messages
      return [] unless messages

      paths = Paths.new(cwd: cwd)
      messages
        .select { |message| completion_report?(message) }
        .flat_map { |message| paths.missing_in(message) }
        .uniq
    end

    def completion_report?(message)
      message.lines.first.to_s.include?("完了")
    end

    def reason(missing)
      "The completion report names files that do not exist: #{missing.join(', ')}. " \
        "Write them before sending again. If a path is expected not to exist, wrap it in <> to send."
    end

    def command = @hook.dig(:tool_input, :command).to_s

    def cwd = @hook[:cwd] || Dir.pwd
  end
end
