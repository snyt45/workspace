require_relative "../lib/ai_answers"
require_relative "../lib/plan"
require_relative "ask"
require_relative "previous"
require_relative "prompts"
require_relative "result"

module Review
  class PlanReview
    LIST_FIELDS = { "範囲" => :scope, "scope" => :scope, "仕様" => :spec, "spec" => :spec, "設計方針" => :design, "設計" => :design, "design" => :design }
    BULLET = /\A\s*(#{LIST_FIELDS.keys.join('|')})\s*([1-9]\d*)\s*\z/
    MAX_LISTED = 100

    def initialize(plan:, repo:, previous: nil)
      @plan = plan
      @repo = repo
      @previous = previous && Previous.new(previous, plan)
    end

    def call
      return Result.new(plan: @plan, rechecked: []) if @previous&.nothing_to_ask?
      answer = Review.ask(prompt, repo: @repo, tools: AskAi::SEARCH_TOOLS, schema: @previous ? AiAnswers::PLAN_ROUND : AiAnswers::PLAN_FINDINGS)
      listed = Review.list_in(answer, "findings")
      raise AskAi::Error, "no findings array in the AI output: #{answer.to_json[0, 200]}" unless listed.all? { it["place"].is_a?(String) && it["text"].is_a?(String) }
      found = listed.each.with_index(1).map { |finding, number| { **finding, "id" => "F#{number}" } }
      Result.new(plan: @plan, findings: found.map { it.slice("id", "place", "text") }, decisions: found.map { decision_of(it) }, rechecked: @previous&.rechecked(Array(answer["previous"])))
    end

    private

    def prompt
      since = "\n## 前の回からの計画の差分\n\n#{@previous.plan_diff}#{@previous.prompt_section}" if @previous
      files = @repo ? "\n\n## 範囲に当たるファイル\n\n#{@plan.scope.map { files_in(it) }.join}" : ""
      "#{Prompts.body('plan', @previous)}\n## 計画\n\n#{@plan.text}#{files}#{since}"
    end

    def files_in(glob)
      found = files.select { Plan.matches?(glob, it) }
      return "- #{glob}: 当たるファイルはまだ無い\n" if found.empty?
      rest = found.size - MAX_LISTED
      ["- #{glob}:", *found.first(MAX_LISTED).map { "  - #{it}" }, *("  - ほか #{rest} 件（Glob で探す）" if rest.positive?)].join("\n") + "\n"
    end

    def files = @files ||= @repo.git("ls-files", "-z", "--cached", "--others", "--exclude-standard").split("\0").uniq.sort

    def decision_of(finding)
      reason = "no evidence shown" if finding["evidence"].to_s.strip.empty?
      reason ||= "points at a bullet unchanged since the previous round" if unchanged?(finding["place"])
      required = finding["required"] == true
      { "finding" => finding["id"], "required" => required && !reason, "reason" => "#{"made optional: #{reason}. " if required && reason}#{finding['reason']}" }
    end

    def unchanged?(place)
      field, number = place.to_s.match(BULLET)&.captures
      return false unless @previous && field
      bullet = @plan.public_send(LIST_FIELDS.fetch(field))[number.to_i - 1]
      bullet && Array(Plan.read(@previous.plan_text).public_send(LIST_FIELDS.fetch(field))).include?(bullet)
    end
  end
end
