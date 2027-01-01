require "json"
require "open3"
require_relative "../../tools/lib/repo"
require_relative "git_command"
require_relative "push"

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

class StackPush
  Failed = Class.new(StandardError)

  def initialize(action)
    @dir = action.dir
    @push = Push.new(action)
  end

  def branches
    out, err, status = Open3.capture3("gh", "stack", "view", "--json", chdir: @dir)
    raise Failed, "gh stack view failed: #{err.strip}" unless status.success?

    data = JSON.parse(out)
    list = data.is_a?(Hash) ? data["branches"] : nil
    raise Failed, "gh stack view returned no branches" unless list.is_a?(Array)

    list.map { it["name"] }
  rescue Errno::ENOENT, JSON::ParserError => e
    raise Failed, "gh stack view failed: #{e.message}"
  end

  def remote = @push.option("--remote") || @push.default_remote

  def range
    @push.range_for(sources, remote: remote)
  end

  private

  def sources
    refs = branches.map { "refs/heads/#{it}" }
    return %w[--branches] if refs.empty? || refs.any? { !@push.readable?(it) }

    refs
  rescue Failed
    %w[--branches]
  end
end

class StackLink
  OPTIONS_WITH_VALUE = %w[--base --remote].freeze
  URL = %r{\Ahttps?://}
  NUMBER = /\A\d+\z/

  def initialize(action)
    @args = action.args
    @push = Push.new(action)
    @repo = Repo.at(action.dir)
  end

  def range
    @push.range_for(sources, remote: remote)
  end

  private

  def sources
    names = targets.reject { it.match?(URL) }
    return %w[--branches] if names.any? { !local_branch?(it) && !it.match?(NUMBER) }

    names.select { local_branch?(it) }.map { "refs/heads/#{it}" }
  end

  def targets
    @args.each_with_index.reject { |arg, at| arg.start_with?("-") || (at.positive? && OPTIONS_WITH_VALUE.include?(@args[at - 1])) }.map(&:first)
  end

  def local_branch?(name) = !@repo.try("rev-parse", "--verify", "--quiet", "refs/heads/#{name}").nil?

  def remote
    return @push.option("--remote") if @push.option("--remote")

    first = targets.find { local_branch?(it) }
    first ? @push.default_remote(first) : @push.default_remote
  end
end
