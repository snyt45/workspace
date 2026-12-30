require_relative "git_command"
require_relative "push"
require_relative "stack_link"
require_relative "stack_push"

class PushRange
  def initialize(action)
    @action = action
  end

  def range
    case @action.kind
    when :pr_create then current_branch_range
    when :stack_push then StackPush.new(@action).range
    when :stack_link then StackLink.new(@action).range
    else Push.new(@action).range
    end
  end

  private

  def current_branch_range
    push = Push.new(GitCommand::Action.new(:push, @action.dir, []))
    push.range_for(["HEAD"])
  end
end
