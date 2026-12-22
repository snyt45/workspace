require "fileutils"
require "open3"
require "tmpdir"

class Repo
  class Failed < StandardError
    attr_reader :reason

    def initialize(message = nil, reason = nil)
      super(message)
      @reason = reason || message.to_s
    end
  end

  attr_reader :dir

  def self.at(folder)
    new(folder)
  rescue Failed, SystemCallError
    nil
  end

  def initialize(folder)
    @dir = folder
    @dir = git("rev-parse", "--show-toplevel").strip
  end

  def git(*args, env: {})
    out, err, status = Open3.capture3(env, "git", "-c", "core.quotePath=false", *args, chdir: @dir)
    raise Failed.new("git #{args.first} failed: #{err.strip}", err.strip.lines.first.to_s.strip) unless status.success?
    out.force_encoding(Encoding::UTF_8).scrub
  end

  def try(*args)
    git(*args).strip
  rescue Failed
    nil
  end

  def head = git("rev-parse", "HEAD").strip
  def branch = git("branch", "--show-current").strip
  def git_dir = @git_dir ||= git("rev-parse", "--absolute-git-dir").strip
  def common_dir = git("rev-parse", "--path-format=absolute", "--git-common-dir").strip
  def text(tree, path) = try("cat-file", "-e", "#{tree}:#{path}") ? git("show", "#{tree}:#{path}") : ""

  def tree_now
    with_index do |env|
      index = File.join(git_dir, "index")
      FileUtils.cp(index, env["GIT_INDEX_FILE"], preserve: true) if File.exist?(index)
      git("add", "-A", env:)
      git("write-tree", env:).strip
    end
  end

  def tree_without(paths, tree)
    return tree if paths.empty?
    with_index do |env|
      git("read-tree", tree, env:)
      git("--literal-pathspecs", "reset", "-q", "HEAD", "--", *paths, env:)
      git("write-tree", env:).strip
    end
  end

  def commit(change, message)
    paths = change.paths
    with_index do |env|
      git("read-tree", change.tree, env:)
      git("commit", "-q", "-m", message, env:)
    end
    git("--literal-pathspecs", "reset", "-q", "HEAD", "--", *paths)
  end

  private

  def with_index = Dir.mktmpdir("gate-index") { |dir| yield({ "GIT_INDEX_FILE" => File.join(dir, "index") }) }
end
