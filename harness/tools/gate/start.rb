class Gate::Start
  REVIEW_PLAN = File.expand_path("../review/review-plan", __dir__)

  def initialize(context)
    @context, @repo, @state = context, context.repo, context.state
  end

  def call(*args)
    raise Gate::Failed, "usage: gate start <plan.yml>" unless args.size == 1 && !args.first.start_with?("-")
    plan_file = args.first
    raise Gate::Failed, "already open: #{@context.start_plan.title} (gate ok or gate abort first)" if @state.open?
    path = File.expand_path(plan_file, @context.cwd)
    raise Gate::Failed, "no plan file: #{plan_file}" unless File.file?(path)
    plan = Plan.read(text = File.read(path, encoding: "UTF-8"))
    raise Gate::Failed, "plan has missing or malformed keys: #{plan.missing.join(', ')}" unless plan.valid?
    review_plan(path)
    carried = @repo.content_hashes(@repo.changed_paths.reject { plan.in_scope?(it) })
    @state.create(plan: { "file" => path, "text" => text }, base: @repo.head, carried: carried)
    puts "opened: #{plan.title} (scope: #{plan.scope.join(', ')})", "plan: #{plan_file}"
    puts "carried in (left alone): #{carried.keys.join(', ')}" unless carried.empty?
  end

  private

  def review_plan(plan_file)
    out, err, status = Open3.capture3(REVIEW_PLAN, plan_file, chdir: @repo.dir)
    raise Gate::Failed, "plan review could not run: #{err.strip.lines.first.to_s.strip.delete_prefix("review-plan: ")}" unless [0, 1].include?(status.exitstatus)
    return if status.success?
    out.lines(chomp: true).each { warn it }
    raise Gate::Failed, "plan review found a required issue; not opened"
  end
end
