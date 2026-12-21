require_relative "git_folder"

module Commit
  class Push
    OPTIONS_WITH_VALUE = %w[-o --push-option --repo --receive-pack --exec].freeze
    ALL = %w[--all --mirror].freeze
    DELETE = %w[--delete -d].freeze
    ALL_BRANCHES = "all branches"
    PARTS_FILE = "harness/parts.yml"
    PARTS_LINES_SHOWN = 20

    def initialize(action)
      @dir = action.dir
      @args = action.args
      @folder = GitFolder.new(@dir)
    end

    def question
      return unless File.directory?(@dir)

      source, = destinations.find { |_source, destination| reaches_default?(destination) }
      return unless source

      "push to #{default} (#{source.empty? ? 'delete' : source} → #{remote}/#{default}, #{unsent_count(source)} commit(s))#{parts_changes(source)}"
    end

    private

    def remote = @remote ||= positional.first || "origin"

    def default
      @default ||= begin
        head = @folder.rev_parse("--abbrev-ref", "#{remote}/HEAD")
        head && head != "#{remote}/HEAD" ? head.delete_prefix("#{remote}/") : "main"
      end
    end

    def current = @current ||= @folder.rev_parse("--abbrev-ref", "HEAD").to_s

    def positional
      skip = false
      @args.reject do |arg|
        skipped = skip
        skip = !skipped && OPTIONS_WITH_VALUE.include?(arg)
        skipped || skip || arg.start_with?("-")
      end
    end

    def destinations
      refspecs = positional.drop(1)
      return [[ALL_BRANCHES, default]] if ALL.any? { @args.include?(it) }
      return [] if refspecs.empty? && @args.include?("--tags")
      return [[current, current]] if refspecs.empty?
      return refspecs.map { ["", it.delete_prefix("refs/heads/")] } if (@args & DELETE).any?

      refspecs.map { source_and_destination(it) }
    end

    def source_and_destination(refspec)
      source, destination = refspec.delete_prefix("+").split(":", 2)
      [source == "HEAD" ? current : source.to_s, (destination || source).delete_prefix("refs/heads/").then { it == "HEAD" ? current : it }]
    end

    def reaches_default?(destination) = destination == default || (destination.include?("*") && File.fnmatch(destination, default))

    def unsent_count(source)
      return "0" if source.empty?

      range = source == ALL_BRANCHES ? ["--branches", "--not", "--remotes=#{remote}"] : ["#{remote}/#{default}..#{source}"]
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
