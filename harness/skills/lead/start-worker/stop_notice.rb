#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require_relative "../../../tools/lib/hc"
require_relative "../../../tools/lib/transcript"

module StartWorker
  class StopNotice
    def initialize(args, input: $stdin)
      @name, @fallback_lead = args
      @input = input
    end

    def call
      destination = lead
      return if notified?(destination)

      Hc.call("send", destination, "#{@name} stopped")
    rescue StandardError
      nil
    end

    private

    def lead
      Hc.json("get", ENV["HC_TERMINAL_ID"].to_s, "--json").dig("labels", "lead") || @fallback_lead
    rescue StandardError
      @fallback_lead
    end

    def notified?(lead)
      path = JSON.parse(@input.read)["transcript_path"].to_s
      return false if path.empty? || !File.file?(path)

      Transcript.new(path).runs_since_incoming.any? { sent_to?(it, lead) }
    rescue StandardError, SystemCallError
      false
    end

    def sent_to?(run, lead)
      command = /\bhc\s+send\s+(?:"#{Regexp.escape(lead)}"|'#{Regexp.escape(lead)}'|#{Regexp.escape(lead)})(?=\s|$)/
      run.command.match?(command) && run.output.match?(/"started"\s*:\s*true/)
    end
  end
end

StartWorker::StopNotice.new(ARGV).call
