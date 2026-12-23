require "json"
require "open3"
require_relative "../lib/push"

module Confidential
  class StackPush
    def initialize(action)
      @dir = action.dir
      @push = Push.new(action)
    end

    def range
      @push.range_for(sources, remote: remote)
    end

    private

    def sources
      refs = stack_branches.map { "refs/heads/#{it}" }
      return %w[--branches] if refs.empty? || refs.any? { !@push.readable?(it) }

      refs
    end

    def remote
      @push.option("--remote") || @push.default_remote
    end

    def stack_branches
      out, _, status = Open3.capture3("gh", "stack", "view", "--json", chdir: @dir)
      return [] unless status.success?

      Array(JSON.parse(out)["branches"]).map { it["name"] }
    rescue Errno::ENOENT, JSON::ParserError
      []
    end
  end
end
