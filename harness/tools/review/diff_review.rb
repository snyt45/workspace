require_relative "../lib/ai_answers"
require_relative "ask"
require_relative "criteria"
require_relative "previous"
require_relative "prompts"
require_relative "result"

module Review
  class DiffReview
    CHUNK_BYTES = 20_000
    CONFIRM_BATCH = 30
    AT_ONCE = 8

    def initialize(plan:, change:, previous: nil, criteria: nil)
      @plan = plan
      @repo = change.repo
      @previous = previous && Previous.new(previous, plan)
      @later = @previous && change.since(@previous.tree)
      @read = @later || change
      @prompts = Prompts.new(plan:, change: @read, criteria: criteria || Criteria.new(root: @repo.dir), previous: @previous)
      @spendings = Queue.new
    end

    def call
      return Result.new(plan: @plan, rechecked: []) if @previous&.nothing_to_ask? && @read.diff.empty?
      findings = both_readers_find
      decisions, answers = confirmed(findings)
      Result.new(plan: @plan, findings:, decisions:, rechecked: @previous&.rechecked(answers), spendings: Array.new(@spendings.size) { @spendings.pop })
    end

    private

    def both_readers_find
      jobs = Criteria::ROLES.keys.product(chunks.each_with_index.to_a)
      found = in_parallel(jobs) { |role, (diff, index)| find(role, diff, chunks.size == 1 ? "" : "（全 #{chunks.size} 部のうちの #{index + 1} 部目。残りは別のレビュアーが読む。ほかの部分に関わる点は Read で確かめる）") }
      found.flatten(1).each.with_index(1).map { |finding, number| { "id" => "F#{number}", **finding } }
    end

    def find(role, diff, part)
      answer = ask(role, @prompts.reader(role, diff, part, AiAnswers::FINDINGS), AskAi::DEFAULT_TOOLS, AiAnswers::FINDINGS)
      listed = Review.list_in(answer, "findings") { it["file"].is_a?(String) && it["line"].is_a?(Integer) && it["text"].is_a?(String) }
      listed.map { { "by" => role.to_s, **it.slice("file", "line", "text") } }
    end

    def chunks
      @chunks ||= @read.diff.split(/^(?=diff --git )/).each_with_object([+""]) do |file, groups|
        groups.last.empty? || groups.last.bytesize + file.bytesize <= CHUNK_BYTES ? groups.last << file : groups << +file
      end
    end

    def confirmed(findings)
      return [[], []] if findings.empty? && !@previous&.required&.any?
      batches = findings.empty? ? [[]] : findings.each_slice(CONFIRM_BATCH).to_a
      results = in_parallel(batches) { |batch| confirm(batch) }
      decisions = results.flat_map(&:first).filter_map do |decision|
        finding = findings.find { it["id"] == decision["finding"] }
        keep_changed_line(decision, finding) if finding
      end
      [decisions, results.flat_map(&:last).uniq { it["finding"] }]
    end

    def keep_changed_line(decision, finding)
      return decision if !@later || decision["required"] != true || @later.added_lines.any? { it.file == finding["file"].to_s.delete_prefix("./") && it.number == finding["line"] }
      { **decision, "required" => false, "reason" => "made optional: points at a line unchanged since the previous round. #{decision['reason']}" }
    end

    def confirm(findings, again: true)
      schema = @previous ? AiAnswers::CONFIRM_ROUND : AiAnswers::DECISIONS
      answer = ask(:confirm, @prompts.confirm(findings, schema), AskAi::SEARCH_TOOLS, schema)
      ids = findings.map { it["id"] }
      decisions = Review.list_in(answer, "decisions").select { ids.include?(it["finding"]) }
      left = findings.reject { |finding| decisions.any? { it["finding"] == finding["id"] } }
      rest = again && left.any? ? confirm(left, again: false) : [[], []]
      [decisions + rest.first, Array(answer["previous"]) + rest.last]
    end

    def ask(role, prompt, tools, schema)
      Review.ask(prompt, repo: @repo, tools:, schema:, on_spending: ->(spending) { @spendings << { "role" => role.to_s, **spending } unless spending.empty? })
    end

    def in_parallel(jobs)
      waiting = Queue.new(jobs.each_with_index).close
      answers = Array.new(jobs.size)
      threads = Array.new([AT_ONCE, jobs.size].min) do
        Thread.new { while (job, index = waiting.pop) do answers[index] = yield job end }.tap { it.report_on_exception = false }
      end
      threads.each { it.join rescue nil }
      threads.each(&:value)
      answers
    end
  end
end
