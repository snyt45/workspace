module Review
  class QuoteCheck
    def initialize(diff)
      @diff = diff
    end

    def call(decision)
      return decision unless decision["required"] == true
      trace = Array(decision["trace"]).grep(Hash)
      absent = trace.find { !quoted?(it) }
      return decision if trace.any? && !absent
      why = absent ? "quoted line not found: #{absent['file']}:#{absent['line']}" : "no quote"
      decision.merge("required" => false, "reason" => "#{why}. #{decision['reason']}")
    end

    private

    def quoted?(place)
      quote = squeezed(place["quote"].to_s.lines.first.to_s)
      text = File.file?(place["file"].to_s) ? File.read(place["file"], encoding: "UTF-8") : ""
      !quote.empty? && [text, @diff].any? { squeezed(it).include?(quote) }
    end

    def squeezed(text) = text.scrub.gsub(/\s+/, " ").strip
  end
end
