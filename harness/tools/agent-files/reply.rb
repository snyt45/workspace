require "json"
require_relative "../lib/failure"

module AgentFiles
  class Reply
    FENCE = "```"

    def initialize(json_text) = @json_text = json_text

    def paths
      in_code = false
      last_reply.split(/\r\n|\n|\r/).filter_map do |line|
        in_code = !in_code if line.strip.start_with?(FENCE)
        path_of(line) unless in_code || line.strip.start_with?(FENCE)
      end.uniq
    end

    private

    def last_reply
      JSON.parse(@json_text)["last_assistant_message"].to_s
    rescue JSON::ParserError => e
      raise Failure, "could not read the reply JSON: #{e.message}"
    end

    def path_of(line)
      text = line.strip.sub(/\A- /, "").delete_prefix("`").delete_suffix("`").strip
      text if text.start_with?("/")
    end
  end
end
