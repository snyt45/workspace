require_relative "../lib/ask_ai"
require_relative "../lib/ai_answers"
require_relative "criteria"
require_relative "diff"
require_relative "failed"
require_relative "prompts"
require_relative "quote_check"
require_relative "review_result"

module Review
  class Reviewer
    CHUNK_BYTES = 20_000
    CONFIRM_BATCH = 4

    def initialize(plan_file:, criteria_file:, base:, gate_files:, gate_checks:, ai_env: {})
      @plan_file = plan_file
      @criteria_file = criteria_file
      @base = base
      @gate_files = gate_files
      @gate_checks = gate_checks
      @ai_env = ai_env
      @count = 0
    end

    def call
      read_plan_criteria_and_diff
      findings = both_reviewers_read
      decisions = required_or_optional(findings)
      items = judged_items(findings, decisions)
      ReviewResult.new(findings:, items:, decisions:, criteria_items: @items, checks: @checks)
    end

    private

    def read_plan_criteria_and_diff
      plan = read(@plan_file)
      @criteria = Criteria.new(read(@criteria_file))
      @checks = @gate_checks.to_s.split("\n").reject(&:empty?)
      diff = Diff.new(@base, @gate_files)
      text = diff.text
      @items = @criteria.items(roles: Criteria::ROLES.values)
      @prompts = Prompts.new(plan:, diff: text, items: @items, checks: @checks)
      @quotes = QuoteCheck.new(text)
      @chunks = diff.chunks(CHUNK_BYTES)
    end

    def read(file)
      raise Failed, "no such file: #{file}" unless File.file?(file)
      File.read(file, encoding: "UTF-8")
    end

    def both_reviewers_read
      reads = Criteria::ROLES.keys.flat_map { |role| @chunks.each_index.map { |part| [role, part] } }
      answers = run_in_parallel_without_thread_report(reads.map { |role, part| -> { findings_of(ask(chunk_prompt(role, part), role)) } })
      reads.zip(answers).flat_map { |(role, _), found| numbered(found, role.to_s) }
    end

    def chunk_prompt(role, part)
      owned = @criteria.owned_by(Criteria::ROLES.fetch(role))
      @prompts.role(role, owned, diff: @chunks.fetch(part), part: @prompts.part_of(part + 1, @chunks.size))
    end

    def run_in_parallel_without_thread_report(jobs)
      Thread.report_on_exception = false
      results = Array.new(jobs.size)
      errors = Array.new(jobs.size)
      threads = jobs.each_with_index.map do |job, index|
        Thread.new do
          results[index] = job.call
        rescue StandardError => e
          errors[index] = e
        end
      end
      threads.each(&:join)
      failure = errors.compact.first
      raise failure if failure
      results
    end

    def findings_of(answer)
      list = answer["findings"]
      raise Failed, "no findings array in the AI output: #{answer.to_json[0, 200]}" unless list.is_a?(Array) && list.all?(Hash)
      list
    end

    def numbered(findings, by) = findings.map { |finding| { "id" => "F#{@count += 1}", "by" => by }.merge(finding.slice("file", "line", "text")) }

    def required_or_optional(findings)
      return [] if findings.empty?
      batches = findings.each_slice(CONFIRM_BATCH).to_a
      run_in_parallel_without_thread_report(batches.map { |batch| -> { traced(batch) } }).flatten(1).map { @quotes.call(it) }
    end

    def traced(findings, again: true)
      wanted = findings.map { it["id"] }
      decisions = ask(@prompts.confirm(findings), :confirm).fetch("decisions", []).grep(Hash).select { wanted.include?(it["finding"]) }
      left = findings.reject { |finding| decisions.any? { it["finding"] == finding["id"] } }
      again && left.any? ? decisions + traced(left, again: false) : decisions
    end

    def judged_items(findings, decisions)
      ask(@prompts.judge(with_required(findings, decisions)), :judge).fetch("items", []).grep(Hash)
    end

    def with_required(findings, decisions)
      required = decisions.select { it["required"] == true }.map { it["finding"] }
      findings.map { it.merge("required" => required.include?(it["id"])) }
    end

    def ask(prompt, role)
      AskAi.call(prompt, command: ENV["REVIEW_AI"], env: @ai_env, schema: AiAnswers::BY_ROLE.fetch(role), seconds: Float(ENV.fetch("REVIEW_AI_TIMEOUT_SECONDS", AskAi::DEFAULT_SECONDS)))
    rescue AskAi::Error => e
      raise Failed, e.message
    end
  end
end
