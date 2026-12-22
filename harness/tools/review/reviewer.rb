require_relative "../lib/ask_ai"
require_relative "../lib/ai_answers"
require_relative "criteria"
require_relative "diff"
require_relative "failed"
require_relative "place_check"
require_relative "prompts"
require_relative "quote_check"
require_relative "review_result"
require_relative "round"

module Review
  class Reviewer
    CHUNK_BYTES = 20_000
    CONFIRM_BATCH = 4
    TOOLS = Hash.new(AskAi::DEFAULT_TOOLS).merge(confirm: AskAi::SEARCH_TOOLS).freeze

    def initialize(plan_file:, criteria_file:, base:, gate_files:, previous: nil)
      @plan_file = plan_file
      @criteria_file = criteria_file
      @base = base
      @gate_files = gate_files
      @previous = previous
      @count = 0
      @spendings = []
    end

    def call
      plan = read(@plan_file)
      @criteria = Criteria.new(read(@criteria_file))
      @round = @previous && Round.new(@previous, plan:, gate_files: @gate_files)
      return ReviewResult.new(findings: [], decisions: [], spendings: @spendings, round: @round, previous_answers: []) if @round&.nothing_to_ask?
      diff = @round ? @round.diff : Diff.new(@base, @gate_files)
      text = diff.text
      @items = @criteria.items(roles: Criteria::ROLES.values)
      @prompts = Prompts.new(plan:, diff: text, items: @items, round: @round)
      @places = PlaceCheck.new
      @quotes = QuoteCheck.new(diff)
      @chunks = diff.chunks(CHUNK_BYTES)
      findings = both_reviewers_read
      decisions, previous = required_or_optional(findings)
      ReviewResult.new(findings:, decisions:, spendings: @spendings, round: @round, previous_answers: previous)
    end

    private

    def read(file)
      raise Failed, "no such file: #{file}" unless File.file?(file)
      File.read(file, encoding: "UTF-8")
    end

    def both_reviewers_read
      reads = Criteria::ROLES.keys.flat_map { |role| @chunks.each_index.map { |part| [role, part] } }
      answers = run_in_parallel_without_thread_report(reads.map { |role, part| -> { array_of(ask(chunk_prompt(role, part), role), "findings") } })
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

    def array_of(answer, key)
      list = answer[key]
      raise Failed, "no #{key} array in the AI output: #{answer.to_json[0, 200]}" unless list.is_a?(Array) && list.all?(Hash)
      list
    end

    def numbered(findings, by) = findings.map { |finding| { "id" => "F#{@count += 1}", "by" => by }.merge(finding.slice("file", "line", "text")) }

    def required_or_optional(findings)
      return [[], []] if findings.empty? && !(@round && @round.required.any?)
      batches = findings.empty? ? [[]] : findings.each_slice(CONFIRM_BATCH).to_a
      results = run_in_parallel_without_thread_report(batches.map { |batch| -> { traced(batch) } })
      by_id = findings.to_h { [it["id"], it] }
      decisions = results.flat_map { it[:decisions] }.map { |decision| @places.call(decision, by_id[decision["finding"]]) }
      decisions = decisions.map { |decision| keep_changed_line(decision, by_id[decision["finding"]]) } if @round
      decisions = decisions.map { @quotes.call(it) }
      [decisions, results.flat_map { it[:previous] }.uniq { it["finding"] }]
    end

    def keep_changed_line(decision, finding)
      return decision unless decision["required"] == true && finding && !@round.changed_line?(finding["file"], finding["line"])
      decision.merge("required" => false, "reason" => "made optional: points at a line unchanged since the previous round. #{decision['reason']}")
    end

    def traced(findings, again: true)
      answer = ask(@prompts.confirm(findings), :confirm)
      wanted = findings.map { it["id"] }
      decisions = array_of(answer, "decisions").select { wanted.include?(it["finding"]) }
      previous = @round ? Array(answer["previous"]).grep(Hash) : []
      left = findings.reject { |finding| decisions.any? { it["finding"] == finding["id"] } }
      return { decisions:, previous: } unless again && left.any?
      retried = traced(left, again: false)
      { decisions: decisions + retried[:decisions], previous: previous + retried[:previous] }
    end

    def ask(prompt, role)
      schema = role == :confirm && @round ? AiAnswers::CONFIRM_ROUND : AiAnswers::BY_ROLE.fetch(role)
      AskAi.call(prompt, command: ENV["REVIEW_AI"], tools: TOOLS[role], schema:, seconds: Float(ENV.fetch("REVIEW_AI_TIMEOUT_SECONDS", AskAi::DEFAULT_SECONDS)), on_spending: ->(spending) { keep_spending(role, spending) })
    rescue AskAi::Error => e
      raise Failed, e.message
    end

    def keep_spending(role, spending)
      @spendings << { "role" => role, **spending } unless spending.empty?
    end
  end
end
