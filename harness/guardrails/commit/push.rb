require_relative "../lib/push"
require_relative "git_folder"

module Commit
  class Push
    ALL_BRANCHES = ::Push::ALL_BRANCHES

    def initialize(action)
      @dir = action.dir
      @push = ::Push.new(action)
      @folder = GitFolder.new(@dir)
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
        head = @folder.rev_parse("--abbrev-ref", "#{remote}/HEAD")
        head && head != "#{remote}/HEAD" ? head.delete_prefix("#{remote}/") : "main"
      end
    end

    def reaches_default?(destination)
      destination == default || (destination.include?("*") && File.fnmatch(destination, default))
    end

    def unsent_count(source)
      return "0" if source.empty?

      range = source == ALL_BRANCHES ? ["--branches", *@push.remote_excludes(remote)] : ["#{remote}/#{default}..#{source}"]
      @folder.count_commits(*range)
    end
  end
end
