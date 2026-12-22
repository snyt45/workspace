require_relative "added_lines"
require_relative "repo"

class Change
  attr_reader :repo, :tree

  def initialize(repo, from:, tree:, within: nil)
    @repo, @from, @tree, @within = repo, from, tree, within
  end

  def paths
    @paths ||= @repo.git("diff", "--name-only", "-z", "--no-renames", @from, @tree).split("\0").then { @within ? it & @within : it }
  end

  def diff = @diff ||= paths.empty? ? "" : @repo.git("--literal-pathspecs", "diff", "--no-color", "--no-renames", @from, @tree, "--", *paths)

  def added_lines = @added_lines ||= AddedLines.in(diff)

  def before(path) = @repo.text(@from, path)
  def after(path) = @repo.text(@tree, path)

  def since(tree) = self.class.new(@repo, from: tree, tree: @tree, within: @within)
end
