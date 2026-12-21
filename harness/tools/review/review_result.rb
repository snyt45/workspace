require "json"

module Review
  class ReviewResult
    def initialize(findings:, items:, decisions:, criteria_items:, checks:)
      @findings = findings
      @items = items
      @decisions = decisions
      @criteria_items = criteria_items
      @checks = checks
    end

    def to_json(*) = JSON.generate("findings" => @findings, "items" => @items, "decisions" => @decisions)

    def problems = item_problems + @findings.flat_map { finding_problems(it) }

    def notices
      @criteria_items.flat_map do |criterion, names|
        names.filter_map do |name|
          item = item_for(criterion, name)
          "指摘の無い不合格を捨てた: #{criterion} / #{name}" if item && item["pass"] == false && !required_finding_attached?(item)
        end
      end
    end

    private

    def item_problems
      @criteria_items.flat_map do |criterion, names|
        names.filter_map do |name|
          item = item_for(criterion, name)
          label = "#{criterion} / #{name}"
          if item.nil? then "item missing from the judgement: #{label}"
          elsif item["pass"] == false then "item failed: #{label}" if required_finding_attached?(item)
          elsif item["pass"] != true then "item failed: #{label}"
          elsif !evidence_found?(item["evidence"]) then "item evidence not verified: #{label}"
          end
        end
      end
    end

    def item_for(criterion, name) = @items.find { it["criterion"] == criterion && it["item"] == name }

    def required_finding_attached?(item)
      Array(item["findings"]).any? do |id|
        @findings.any? { it["id"] == id } && @decisions.any? { it["finding"] == id && it["required"] == true }
      end
    end

    def evidence_found?(evidence)
      evidence.is_a?(Hash) && (@checks.include?(evidence["check"]) || place_exists?(evidence))
    end

    def place_exists?(evidence)
      file = evidence["file"].to_s
      line = evidence["line"]
      File.file?(file) && line.is_a?(Integer) && line.between?(1, File.foreach(file).count)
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
