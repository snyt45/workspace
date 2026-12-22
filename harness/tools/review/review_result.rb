require "json"

module Review
  class ReviewResult
    def initialize(findings:, decisions:, spendings:, round: nil, previous_answers: [])
      @round = round
      @previous = build_previous(Array(previous_answers).grep(Hash))
      @findings = findings.dup
      @decisions = decisions.dup
      @previous.reject { it["fixed"] }.each do |kept|
        id = "F#{@findings.size + 1}"
        @findings << kept.slice("file", "line", "text").merge("id" => id, "by" => kept["by"] || "previous")
        @decisions << { "finding" => id, "required" => true, "reason" => "not fixed since the previous round: #{kept['reason']}" }
      end
      @spendings = spendings
    end

    def to_json(*)
      answer = { "findings" => @findings, "decisions" => @decisions }
      answer["previous"] = @previous if @round
      answer["spendings"] = @spendings unless @spendings.empty?
      JSON.generate(answer)
    end

    def problems = @findings.flat_map { finding_problems(it) }

    private

    def build_previous(answers)
      return [] unless @round
      by_id = answers.to_h { [it["finding"], it] }
      @round.required.map do |finding|
        answer = by_id[finding["id"]]
        { "finding" => finding["id"], "by" => finding["by"], "file" => finding["file"], "line" => finding["line"], "text" => finding["text"],
          "fixed" => answer ? answer["fixed"] == true : false, "reason" => answer ? answer["reason"].to_s : "no answer from the AI" }
      end
    end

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
