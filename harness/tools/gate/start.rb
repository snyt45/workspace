require "tempfile"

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
    optional = review_plan(path)
    carried = @repo.content_hashes(@repo.changed_paths.reject { plan.in_scope?(it) })
    @state.create(plan: { "file" => path, "text" => text }, base: @repo.head, carried: carried)
    puts "opened: #{plan.title} (scope: #{plan.scope.join(', ')})", "plan: #{plan_file}"
    optional.each { puts it }
    puts "carried in (left alone): #{carried.keys.join(', ')}" unless carried.empty?
  end

  private

  def review_plan(plan_file)
    Tempfile.create("gate-plan-review") do |result|
      out, err, status = Open3.capture3(REVIEW_PLAN, plan_file, "--save-result", result.path, chdir: @repo.dir)
      raise Gate::Failed, "plan review could not run: #{err.strip.lines.first.to_s.strip.delete_prefix("review-plan: ")}" unless [0, 1].include?(status.exitstatus)
      unless status.success?
        out.lines(chomp: true).each { warn it }
        raise Gate::Failed, "plan review found a required issue; not opened"
      end
      optional_findings(result.path)
    end
  end

  def optional_findings(result_file)
    data = JSON.parse(File.read(result_file))
    findings = data.fetch("findings", []).to_h { |finding| [finding["id"], finding] }
    data.fetch("decisions", []).filter_map do |decision|
      finding = findings[decision["finding"]]
      next if decision["required"] || finding.nil?
      "optional finding #{decision['finding']} (#{finding['place']}) #{finding['text']} (#{decision['reason']})"
    end
  end
end
