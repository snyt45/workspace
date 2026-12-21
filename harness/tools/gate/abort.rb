class Gate::Abort
  def initialize(context) = (@context, @state = context, context.state)

  def call
    @context.keep_record("abort", @context.repo.own_paths(@state.carried), nil) if @state.open? && @state.attempts.any? { it["reviewed"] }
    @state.delete if @state.open?
    puts "closed"
  end
end
