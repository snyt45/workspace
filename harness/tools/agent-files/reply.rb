require "json"
require_relative "failed"

module AgentFiles
  class Reply
    LINE_BREAK = /\r\n|\n|\r/
    FENCE = "```"
    LIST_MARK = /\A- /

    def initialize(json_text)
      @json_text = json_text
    end

    def paths
      in_code = false
      last_reply.split(LINE_BREAK).filter_map do |line|
        in_code = !in_code if line.strip.start_with?(FENCE)
        path_of(line) unless in_code || line.strip.start_with?(FENCE)
      end.uniq
    end

    private

    def last_reply
      JSON.parse(@json_text)["last_assistant_message"].to_s
    rescue JSON::ParserError => e
      raise Failed, "could not read the reply JSON: #{e.message}"
    end

    def path_of(line)
      text = line.strip.sub(LIST_MARK, "").delete_prefix("`").delete_suffix("`").strip
      text if text.start_with?("/")
    end
  end
end
