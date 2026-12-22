require "json"
require_relative "failed"

module Review
  class PlanReviewResult
    def initialize(asked, round: nil, previous: nil)
      raise Failed, "no findings array in the AI output" unless well_formed?(asked)
      @asked = asked
      @round = round
      @answers = Array(previous).grep(Hash).to_h { [it["finding"], it] }
    end

    def to_json(*) = JSON.generate({ "findings" => findings, "decisions" => decisions, "previous" => (previous if @round) }.compact)

    def problems = decisions.zip(findings).select { |decision, _| decision["required"] }.map { |decision, finding| required_line(finding, decision) }

    private

    def well_formed?(list) = list.is_a?(Array) && list.all? { it.is_a?(Hash) && it["place"].is_a?(String) && it["text"].is_a?(String) }

    def findings = @findings ||= (@asked + unfixed).each_with_index.map { |asked, i| { "id" => id_of(i), "place" => asked["place"], "text" => asked["text"] } }

    def decisions = @decisions ||= @asked.each_with_index.map { |asked, i| decision_of(asked, id_of(i)) } + unfixed_decisions

    def previous
      @previous ||= (@round ? @round.required : []).map do |finding|
        answer = @answers[finding["id"]]
        { "finding" => finding["id"], "place" => finding["place"], "text" => finding["text"], "fixed" => answer&.fetch("fixed", nil) == true, "reason" => answer ? answer["reason"].to_s : "no answer from the AI" }
      end
    end

    def unfixed = previous.reject { it["fixed"] }

    def unfixed_decisions = unfixed.each_with_index.map { |kept, i| { "finding" => id_of(@asked.size + i), "required" => true, "reason" => "not fixed since the previous round: #{kept['reason']}" } }

    def id_of(index) = "F#{index + 1}"

    def decision_of(asked, id)
      required = asked["required"] == true && !asked["evidence"].to_s.strip.empty?
      reason = asked["reason"].to_s
      reason = "made optional: no evidence shown. #{reason}" if asked["required"] == true && !required
      if required && @round&.unchanged?(asked["place"])
        required = false
        reason = "made optional: points at a bullet unchanged since the previous round. #{reason}"
      end
      { "finding" => id, "required" => required, "reason" => reason }
    end

    def required_line(finding, decision) = "required finding: #{finding['id']} (#{finding['place']}) #{finding['text']} (#{decision['reason']})"
  end
end
