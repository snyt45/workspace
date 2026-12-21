require_relative "../lib/ask_ai"
require_relative "../lib/ai_answers"
require_relative "criteria"
require_relative "failed"
require_relative "prompts"
require_relative "quote_check"
require_relative "verdict"

module Review
  class Reviewer
    def initialize(plan:, criteria:, diff:, checks:)
      @criteria = criteria
      @items = criteria.items(roles: Criteria::ROLES.values)
      @checks = checks
      @prompts = Prompts.new(plan:, diff:, items: @items, checks:)
      @quotes = QuoteCheck.new(diff)
      @count = 0
      Thread.report_on_exception = false
    end

    def call
      findings = first_and_adversarial
      decisions = findings.empty? ? [] : confirmed(findings).map { @quotes.call(it) }
      judged = ask(@prompts.judge(with_required(findings, decisions)), :judge).fetch("items", []).grep(Hash)
      Verdict.new(findings:, items: judged, decisions:, criteria_items: @items, checks: @checks)
    end

    private

    def first_and_adversarial
      answers = Criteria::ROLES.keys.map { |role| Thread.new { findings_of(ask(@prompts.role(role, @criteria.owned_by(Criteria::ROLES.fetch(role))), role)) } }.map(&:value)
      Criteria::ROLES.keys.zip(answers).flat_map { |role, found| number(found, role.to_s) }
    end

    def findings_of(answer)
      list = answer["findings"]
      raise Failed, "no findings array in the AI output: #{answer.to_json[0, 200]}" unless list.is_a?(Array) && list.all?(Hash)
      list
    end

    def number(findings, by) = findings.map { |finding| { "id" => "F#{@count += 1}", "by" => by }.merge(finding.slice("file", "line", "text")) }

    def confirmed(findings, again: true)
      decisions = ask(@prompts.confirm(findings), :confirm).fetch("decisions", []).grep(Hash)
      left = findings.reject { |finding| decisions.any? { it["finding"] == finding["id"] } }
      again && left.any? ? decisions + confirmed(left, again: false) : decisions
    end

    def with_required(findings, decisions)
      required = decisions.select { it["required"] == true }.map { it["finding"] }
      findings.map { it.merge("required" => required.include?(it["id"])) }
    end

    def ask(prompt, role)
      AskAi.call(prompt, command: ENV["REVIEW_AI"], schema: AiAnswers::BY_ROLE.fetch(role), seconds: Float(ENV.fetch("REVIEW_AI_TIMEOUT_SECONDS", AskAi::DEFAULT_SECONDS)))
    rescue AskAi::Error => e
      raise Failed, e.message
    end
  end
end
