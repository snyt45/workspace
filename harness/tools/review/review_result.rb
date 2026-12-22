require "json"

module Review
  class ReviewResult
    def initialize(findings:, decisions:)
      @findings = findings
      @decisions = decisions
    end

    def to_json(*) = JSON.generate("findings" => @findings, "decisions" => @decisions)

    def problems = @findings.flat_map { finding_problems(it) }

    private

    def finding_problems(finding)
      decision = @decisions.find { it["finding"] == finding["id"] }
      place = "#{finding['id']} (#{finding['file']}:#{finding['line']})"
      if decision.nil? then ["finding has no decision: #{place}"]
      elsif ![true, false].include?(decision["required"]) then ["decision of the finding has no boolean required: #{place}"]
      elsif decision["required"] == true then ["required finding: #{place} #{finding['text']} (#{decision['reason']})"]
      else []
      end
    end
  end
end
