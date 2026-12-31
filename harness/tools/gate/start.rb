require "shellwords"
require_relative "label"
require_relative "plan_file"
require_relative "work"
require_relative "workers"

class Gate::Start
  def initialize(work) = @work = work

  def call(path)
    raise Gate::Failed, "only the lead opens a plan; ask the lead to run gate start" if Gate::WorkerTerminal.new.worker?
    raise Gate::Failed, "already open: #{@work.plan.title} (gate ok or gate abort first)" if @work.open?
    plan_file = Gate::PlanFile.new(path, @work)
    file = plan_file.path
    plan = plan_file.read
    raise Gate::Failed, "plan review has not passed for this plan; not opened. run first: gate plan #{Shellwords.escape(file)}" unless passed?(file, plan)
    @work.open(file, plan)
    Gate::Workers.new(@work.repo.dir).working
    puts "opened: #{plan.title} (scope: #{plan.scope.join(', ')})", "plan: #{file}"
    puts "carried in (left alone): #{@work.carried.join(', ')}" unless @work.carried.empty?
  end

  private

  def passed?(file, plan)
    review = @work.records.plan_review(file)
    !review.nil? && review["passed"] == true && review["plan"] == plan.text
  end
end
