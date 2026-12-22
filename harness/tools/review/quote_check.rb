module Review
  class QuoteCheck
    def initialize(diff)
      @diff = diff
    end

    def call(decision)
      return decision unless decision["required"] == true
      trace = Array(decision["trace"]).grep(Hash)
      missing = trace.find { !quoted?(it) }
      added = trace.any? { added?(it) }
      return decision if trace.any? && !missing && added
      why = if trace.empty? then "no quote"
            elsif missing then "quoted line not found: #{missing['file']}:#{missing['line']}"
            else
              place = trace.find { !added?(it) }
              "quoted line is not in the added lines of the diff: #{place['file']}:#{place['line']}"
            end
      decision.merge("required" => false, "reason" => "#{why}. #{decision['reason']}")
    end

    private

    def quoted?(place)
      quote = squeezed(place["quote"].to_s.lines.first.to_s)
      text = File.file?(place["file"].to_s) ? File.read(place["file"], encoding: "UTF-8") : ""
      !quote.empty? && [text, @diff.text].any? { squeezed(it).include?(quote) }
    end

    def added?(place)
      quote = squeezed(place["quote"].to_s.lines.first.to_s)
      return false if quote.empty?
      path = place["file"].to_s.delete_prefix("./")
      (@diff.added_lines[path] || {}).values.any? { squeezed(it).include?(quote) }
    end

    def squeezed(text) = text.scrub.gsub(/\s+/, " ").strip
  end
end
