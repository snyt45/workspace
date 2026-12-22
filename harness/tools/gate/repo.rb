require "tmpdir"

class Gate::Repo
  attr_reader :dir

  def self.top_of(folder)
    out, _, status = Open3.capture3("git", "rev-parse", "--show-toplevel", chdir: folder)
    status.success? ? out.strip : folder
  end

  def initialize(dir)
    @dir = dir
  end

  def git(*args, env: {})
    out, err, status = Open3.capture3(env, "git", *args, chdir: @dir)
    raise Gate::Failed, "git #{args.first} failed: #{err.strip}" unless status.success?
    out
  end

  def head = git("rev-parse", "HEAD").strip
  def changed_paths = git("status", "--porcelain", "-z", "--no-renames", "--untracked-files=all").split("\0").reject(&:empty?).map { it[3..] }.sort
  def own_paths(carried) = changed_paths - carried.keys
  def touched(carried) = carried.reject { |path, hash| content_hash(path) == hash }.keys
  def content_hashes(paths) = paths.to_h { [it, content_hash(it)] }

  def present?(path)
    file = File.join(@dir, path)
    !under_link?(path) && (File.symlink?(file) || File.file?(file) || File.exist?(File.join(file, ".git")))
  end

  def tree(base, paths)
    Dir.mktmpdir("gate-tree") do |dir|
      env = { "GIT_INDEX_FILE" => File.join(dir, "index") }
      git("read-tree", base, env:)
      existing, missing = paths.partition { present?(it) }
      git("add", "-A", "--", *existing, env:) unless existing.empty?
      git("update-index", "--force-remove", "--", *missing, env:) unless missing.empty?
      git("write-tree", env:).strip
    end
  end

  private

  def under_link?(path)
    parent = File.dirname(path)
    parent != "." && (File.symlink?(File.join(@dir, parent)) || under_link?(parent))
  end

  def content_hash(path)
    file = File.join(@dir, path)
    return "deleted" unless present?(path)
    return "link #{File.readlink(file)}" if File.symlink?(file)
    File.file?(file) ? Digest::SHA256.file(file).hexdigest : "deleted"
  end
end
