require_relative "../review/plan_review"
require_relative "work"

class Gate::Start
  def initialize(work) = @work = work

  def call(*args)
    raise Gate::Failed, "usage: gate start <plan.yml>" unless args.size == 1 && !args.first.start_with?("-")
    raise Gate::Failed, "already open: #{@work.plan.title} (gate ok or gate abort first)" if @work.open?
    file = File.expand_path(args.first, @work.folder)
    plan = readable_plan(file)
    review = reviewed(file, plan)
    raise Gate::Failed, ["plan review found a required issue; not opened", *review.previous_lines, *review.required_lines].join("\n") unless review.passed?
    @work.open(file, plan)
    puts "opened: #{plan.title} (scope: #{plan.scope.join(', ')})", "plan: #{file}", review.previous_lines, review.optional_lines
    puts "carried in (left alone): #{@work.carried.join(', ')}" unless @work.carried.empty?
  end

  private

  def readable_plan(file)
    raise Gate::Failed, "no plan file: #{file}" unless File.file?(file)
    plan = Plan.read(File.read(file, encoding: "UTF-8"))
    raise Gate::Failed, "plan has missing or malformed keys: #{plan.missing.join(', ')}" unless plan.valid?
    plan
  end

  def reviewed(file, plan)
    review = Review::PlanReview.new(plan:, repo: @work.repo, previous: @work.records.plan_review(file)).call
    @work.records.keep_plan_review(file, review.to_h)
    review
  rescue AskAi::Error => e
    raise Gate::Failed, "plan review could not run: #{e.message}"
  end
end
