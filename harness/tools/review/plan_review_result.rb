require "json"
require_relative "failed"

module Review
  class PlanReviewResult
    def initialize(asked)
      raise Failed, "no findings array in the AI output" unless well_formed?(asked)
      @asked = asked
    end

    def to_json(*) = JSON.generate("findings" => findings, "decisions" => decisions)

    def problems = decisions.zip(findings).select { |decision, _| decision["required"] }.map { |decision, finding| required_line(finding, decision) }

    private

    def well_formed?(list) = list.is_a?(Array) && list.all? { it.is_a?(Hash) && it["place"].is_a?(String) && it["text"].is_a?(String) }

    def findings = @findings ||= @asked.each_with_index.map { |asked, i| { "id" => id_of(i), "place" => asked["place"], "text" => asked["text"] } }

    def decisions = @decisions ||= @asked.each_with_index.map { |asked, i| decision_of(asked, id_of(i)) }

    def id_of(index) = "F#{index + 1}"

    def decision_of(asked, id)
      required = asked["required"] == true && !asked["evidence"].to_s.strip.empty?
      reason = asked["reason"].to_s
      reason = "made optional: no evidence shown. #{reason}" if asked["required"] == true && !required
      { "finding" => id, "required" => required, "reason" => reason }
    end

    def required_line(finding, decision) = "required finding: #{finding['id']} (#{finding['place']}) #{finding['text']} (#{decision['reason']})"
  end
end
