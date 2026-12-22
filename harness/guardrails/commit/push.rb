require_relative "../lib/push"
require_relative "git_folder"

module Commit
  class Push
    ALL_BRANCHES = ::Push::ALL_BRANCHES
    PARTS_FILE = "harness/parts.yml"
    PARTS_LINES_SHOWN = 20

    def initialize(action)
      @dir = action.dir
      @push = ::Push.new(action)
      @folder = GitFolder.new(@dir)
    end

    def question
      return unless File.directory?(@dir)

      source, = @push.destinations.find { |_source, destination| reaches_default?(destination) }
      return unless source

      "push to #{default} (#{source.empty? ? 'delete' : source} → #{remote}/#{default}, #{unsent_count(source)} commit(s))#{parts_changes(source)}"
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

    def parts_changes(source)
      target = source == ALL_BRANCHES ? default : source
      return "" if target.empty?

      changed, error = @folder.diff_lines("#{remote}/#{default}...#{target}", PARTS_FILE)
      return "\n#{PARTS_FILE} changes: could not read the diff (#{error})" unless changed
      return "" if changed.empty?

      rest = changed.size - PARTS_LINES_SHOWN
      shown = changed.first(PARTS_LINES_SHOWN) + (rest.positive? ? ["... and #{rest} more line(s)"] : [])
      "\n#{PARTS_FILE} changes:\n#{shown.join("\n")}"
    end
  end
end
