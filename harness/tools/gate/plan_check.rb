require "fileutils"
require_relative "../review/plan_review"
require_relative "fixes"
require_relative "plan_file"
require_relative "progress"
require_relative "work"

class Gate::PlanCheck
  HINTS = {
    "title" => "#{Plan::TITLE_CHARS}字以内の文",
    "purpose" => "#{Plan::PURPOSE_SENTENCES}文まで",
    "scope" => "glob の配列",
    "spec" => "文の配列。1文に成り立つことを1つ",
    "design" => "文の配列",
  }
  TEMPLATE = (Plan::TEXT_KEYS + Plan::LIST_KEYS).map { "# #{HINTS.fetch(it)}\n#{it}:\n" }.join

  REVIEWING = "計画のレビュー中"

  def initialize(work)
    @work = work
    @progress = Gate::Progress.new
  end

  def call(path)
    plan_file = Gate::PlanFile.new(path, @work)
    return write_template(plan_file.path) unless File.exist?(plan_file.path)
    reviewed(plan_file.path, plan_file.read)
  end

  private

  def write_template(file)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, TEMPLATE)
    puts "wrote an empty plan: #{file}", "fill in the keys, then run again: gate plan #{Shellwords.escape(file)}"
    @progress.keep_planning
  end

  def reviewed(file, plan)
    Gate::Fixes.new(@work.repo).resolve(plan)
    review = @progress.during(REVIEWING) { Review::PlanReview.new(plan:, repo: @work.repo, previous: @work.records.plan_review(file)).call }
    @work.records.keep_plan_review(file, review.to_h.merge("passed" => review.passed?))
    raise Gate::Failed, ["plan review found a required issue; not passed", *review.previous_lines, *review.required_lines].join("\n") unless review.passed?
    puts "passed: #{plan.title}", "plan: #{file}", review.previous_lines, review.optional_lines
  rescue AskAi::Error => e
    raise Gate::Failed, "plan review could not run: #{e.message}"
  end
end
