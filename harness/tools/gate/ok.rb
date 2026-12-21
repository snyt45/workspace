class Gate::Ok
  CO_AUTHOR = "Created by author with Claude Code"

  def initialize(context)
    @context, @repo, @state = context, context.repo, context.state
  end

  def call
    raise Gate::Failed, "check has not passed (run gate check)" unless @state.passed
    raise Gate::Failed, "HEAD moved since start" unless @repo.head == @state.base
    paths = @repo.own_paths(@state.carried)
    raise Gate::Failed, "diff changed since check (run gate check again)" unless @context.build_check(nil).fingerprint(paths) == @state.passed
    raise Gate::Failed, "touched carried-in files: #{@repo.touched(@state.carried).join(', ')}" unless @repo.touched(@state.carried).empty?
    plan = @context.start_plan
    Gate::Commit.new(@repo, @context.index).call(paths, [plan.title, plan.purpose, CO_AUTHOR].join("\n\n"))
    @context.keep_record("ok", paths, @repo.head)
    puts "committed: #{@repo.git('log', '-1', '--format=%h %s').strip}"
  end
end
