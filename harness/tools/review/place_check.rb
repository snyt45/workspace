module Review
  class PlaceCheck
    def call(decision, finding)
      return decision unless decision["required"] == true
      return decision if finding && exists?(finding["file"], finding["line"])
      where = finding ? "#{finding['file']}:#{finding['line']}" : "unknown place"
      why = "place is not in the working tree: #{where}"
      decision.merge("required" => false, "reason" => "#{why}. #{decision['reason']}")
    end

    private

    def exists?(file, line)
      path = file.to_s
      return false unless File.file?(path)
      return false unless line.is_a?(Integer) && line >= 1
      lines_of(path) >= line
    end

    def lines_of(path)
      File.read(path, encoding: "UTF-8").scrub.lines.size
    rescue SystemCallError
      0
    end
  end
end
