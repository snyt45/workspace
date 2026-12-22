class Gate::CheckCommand
  def initialize(context) = @context = context

  def call(*args)
    limit = Gate::Context::MAX_FAILURES
    raise Gate::Failed, "#{limit} failures. ask the lead to look at the plan again, then gate abort and gate start" if @context.failures >= limit
    check = @context.build_check(Gate::Screen.new, approve_comments: args.include?("--approve-comments"))
    check.call
  ensure
    @context.state.add_attempt(check.attempt) if check
  end
end
