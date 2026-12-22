require_relative "../../tools/lib/repo"

class Push
  attr_reader :repo

  OPTIONS_WITH_VALUE = %w[-o --push-option --repo --receive-pack --exec].freeze
  ALL = %w[--all --mirror].freeze
  DELETE = %w[--delete -d].freeze
  ALL_BRANCHES = "all branches"

  def initialize(action)
    @dir = action.dir
    @args = action.args
    @repo = Repo.at(@dir)
  end

  def destinations
    return [[ALL_BRANCHES, "*"]] if (ALL & @args).any?
    return [] if refspecs.empty? && @args.include?("--tags")
    return [[current, current]] if refspecs.empty?
    return refspecs.map { ["", it.delete_prefix("refs/heads/")] } if delete?

    refspecs.map { source_and_destination(it) }
  end

  def range
    range_for(range_selectors)
  end

  def range_for(sources, remote: range_remote)
    [*sources, *remote_excludes(remote)] unless sources.empty?
  end

  def remote
    positional.first || "origin"
  end

  def remote_excludes(remote)
    ["--not", "--remotes=#{remote}"]
  end

  def default_remote
    @repo&.try("config", "--get", "branch.#{current}.pushRemote") ||
      @repo&.try("config", "--get", "remote.pushDefault") ||
      @repo&.try("config", "--get", "branch.#{current}.remote") ||
      "origin"
  end

  def option(name)
    at = @args.index { it == name || it.start_with?("#{name}=") }
    return unless at

    @args[at].include?("=") ? @args[at].split("=", 2).last : @args[at + 1]
  end

  def readable?(source)
    source.include?("*") || !@repo&.try("rev-parse", "--verify", "--quiet", "#{source}^{commit}").nil?
  end

  private

  def range_remote
    positional.first ||
      option("--repo") ||
      default_remote
  end

  def current
    @current ||= @repo&.try("rev-parse", "--abbrev-ref", "HEAD").to_s
  end

  def matching_branches(remote)
    local = refnames("refs/heads")
    present = refnames("refs/remotes/#{remote}").map { it.delete_prefix("refs/remotes/#{remote}/") }
    local.select { |ref| present.include?(ref.delete_prefix("refs/heads/")) }
  end

  def refnames(prefix)
    @repo&.try("for-each-ref", "--format=%(refname)", prefix).to_s.lines(chomp: true)
  end

  def delete?
    (DELETE & @args).any?
  end

  def positional
    skip = false
    @args.reject do |arg|
      skipped = skip
      skip = !skipped && OPTIONS_WITH_VALUE.include?(arg)
      skipped || skip || arg.start_with?("-")
    end
  end

  def refspecs
    positional.drop(1)
  end

  def source_and_destination(refspec)
    source, destination = refspec.delete_prefix("+").split(":", 2)
    source = current if source == "HEAD"
    destination = (destination || source).delete_prefix("refs/heads/")
    [source.to_s, destination == "HEAD" ? current : destination]
  end

  def range_selectors
    all = @args.include?("--all") || @args.include?("--branches")
    selectors = [
      ("--branches" if all),
      ("--all" if @args.include?("--mirror")),
      ("--tags" if @args.include?("--tags"))
    ].compact
    sources = destinations.map(&:first).reject { it.empty? || it == ALL_BRANCHES }
    sources += matching_branches(range_remote) if refspecs.any? { it.delete_prefix("+") == ":" }
    return selectors if sources.empty?
    return (selectors + %w[--branches --tags]).uniq if sources.any? { !readable?(it) }

    selectors + sources.map { it.include?("*") ? "--glob=#{it}" : it }
  end
end
