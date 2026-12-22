require_relative "../lib/push"

module Commit
  class Push
    ALL_BRANCHES = ::Push::ALL_BRANCHES

    def initialize(action)
      @dir = action.dir
      @push = ::Push.new(action)
      @folder = @push.repo
    end

    def question
      return unless File.directory?(@dir)

      source, = @push.destinations.find { |_source, destination| reaches_default?(destination) }
      return unless source

      "push to #{default} (#{source.empty? ? 'delete' : source} → #{remote}/#{default}, #{unsent_count(source)} commit(s))"
    end

    private

    def remote
      @push.remote
    end

    def default
      @default ||= begin
        head = @folder&.try("rev-parse", "--abbrev-ref", "#{remote}/HEAD")
        head && head != "#{remote}/HEAD" ? head.delete_prefix("#{remote}/") : "main"
      end
    end

    def reaches_default?(destination)
      destination == default || (destination.include?("*") && File.fnmatch(destination, default))
    end

    def unsent_count(source)
      return "0" if source.empty?

      range = source == ALL_BRANCHES ? ["--branches", *@push.remote_excludes(remote)] : ["#{remote}/#{default}..#{source}"]
      @folder&.try("rev-list", "--count", *range) || "unknown"
    end
  end
end
