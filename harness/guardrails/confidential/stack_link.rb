require_relative "../../tools/lib/repo"
require_relative "../lib/push"

module Confidential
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
end
