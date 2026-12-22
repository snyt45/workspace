module Review
  class Result
    def initialize(plan:, findings: [], decisions: [], rechecked: nil, spendings: [])
      @plan, @rechecked, @spendings = plan, rechecked, spendings
      unfixed = rechecked.to_a.reject { it["fixed"] }.each.with_index(findings.size + 1).map { |finding, number| { **finding.except("finding", "fixed", "reason"), "id" => "F#{number}", "why" => "not fixed since the previous round: #{finding['reason']}" } }
      @findings = findings + unfixed.map { it.except("why") }
      @decisions = decisions + unfixed.map { { "finding" => it["id"], "required" => true, "reason" => it["why"] } }
    end

    def passed? = @findings.all? { decision_of(it)&.fetch("required", nil) == false }

    def to_h = { "plan" => @plan.text, "findings" => @findings, "decisions" => @decisions, "previous" => @rechecked, "spendings" => @spendings.any? ? @spendings : nil }.compact

    def required_lines
      @findings.filter_map do |finding|
        decision = decision_of(finding)
        place = "#{finding['id']} (#{place_of(finding)})"
        if decision.nil? then "finding has no decision: #{place}"
        elsif ![true, false].include?(decision["required"]) then "decision of the finding has no boolean required: #{place}"
        elsif decision["required"] == true then "required finding: #{place} #{finding['text']} (#{decision['reason']})"
        end
      end
    end

    def optional_lines = lines("optional") { it["required"] == false }
    def previous_lines = @rechecked.to_a.map { "previous finding #{it['finding']} (#{place_of(it)}) #{it['fixed'] ? 'fixed' : 'not fixed'}: #{it['text']} (#{it['reason']})" }

    private

    def lines(kind)
      @findings.map { [it, decision_of(it)] }.select { |_, decision| yield decision }.map { |finding, decision| "#{kind} finding: #{finding['id']} (#{place_of(finding)}) #{finding['text']} (#{decision['reason']})" }
    end

    def decision_of(finding) = @decisions.find { it["finding"] == finding["id"] }

    def place_of(finding) = finding["place"] || "#{finding['file']}:#{finding['line']}"
  end
end
