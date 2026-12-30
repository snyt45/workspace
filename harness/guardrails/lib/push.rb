require_relative "../../tools/lib/repo"

class Push
  attr_reader :repo

  OPTIONS_WITH_VALUE = %w[-o --push-option --repo --receive-pack --exec].freeze
  ALL = %w[--all --branches --mirror].freeze
  DELETE = %w[--delete -d].freeze
  ALL_BRANCHES = "all branches"

  def initialize(action)
    @dir = action.dir
    @args = action.args
    @repo = Repo.at(@dir)
  end

  def destinations
    return [[ALL_BRANCHES, "*"]] if all_branches?
    return [] if refspecs.empty? && given?("--tags")
    return refspecs.map { ["", branch_name(it)] } if delete? && !refspecs.empty?

    sent = refspecs.empty? ? [default_refspec] : refspecs
    sent.flat_map { matching?(it) ? matching_pairs : [source_and_destination(it)] }
  end

  def range
    range_for(range_selectors)
  end

  def tags? = given?("--tags")

  def range_for(sources, remote: self.remote)
    [*sources, *remote_excludes(remote)] unless sources.empty?
  end

  def remote
    positional.first || option("--repo") || default_remote
  end

  def remote_excludes(remote)
    ["--not", "--remotes=#{remote}"]
  end

  def default_remote(branch = current)
    config("branch.#{branch}.pushRemote") || config("remote.pushDefault") || config("branch.#{branch}.remote") || "origin"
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

  def current
    @current ||= @repo&.try("rev-parse", "--abbrev-ref", "HEAD").to_s
  end

  def config(key)
    @repo&.try("config", "--get", key)
  end

  def all_branches?
    ALL.any? { given?(it) }
  end

  # 理由: git は長いオプションを、ほかと区別できる所まで省略しても受け付ける
  def given?(option)
    @args.any? { it.length > 2 && it.start_with?("--") && option.start_with?(it) }
  end

  def default_refspec
    case config("push.default")
    when "matching" then ":"
    when "upstream", "tracking" then "HEAD:#{config("branch.#{current}.merge") || 'HEAD'}"
    else "HEAD"
    end
  end

  def branch_name(ref)
    ref.sub(%r{\A(refs/)?heads/}, "")
  end

  def head?(name)
    %w[HEAD @].include?(name)
  end

  def matching?(refspec)
    refspec.delete_prefix("+") == ":"
  end

  def matching_pairs
    present = refnames("refs/remotes/#{remote}").map { it.delete_prefix("refs/remotes/#{remote}/") }
    refnames("refs/heads").map { [it, it.delete_prefix("refs/heads/")] }.select { |_ref, name| present.include?(name) }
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
    source = current if head?(source)
    destination = branch_name(destination || source)
    [source.to_s, head?(destination) ? current : destination]
  end

  def range_selectors
    every = given?("--mirror") ? "--all" : ("--branches" if all_branches?)
    selectors = [
      every,
      ("--tags" if given?("--tags"))
    ].compact
    sources = destinations.map(&:first).reject { it.empty? || it == ALL_BRANCHES }
    return selectors if sources.empty?
    return (selectors + %w[--branches --tags]).uniq if sources.any? { !readable?(it) }

    selectors + sources.map { it.include?("*") ? "--glob=#{it}" : it }
  end
end
