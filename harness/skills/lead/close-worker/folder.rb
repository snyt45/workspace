require_relative "../../../tools/lib/repo"
require_relative "../../../tools/lib/failure"

module CloseWorker
  class Folder
    attr_reader :path

    def initialize(path) = @path = path

    def missing? = !File.directory?(@path)
    def main? = repo.git_dir == repo.common_dir
    def uncommitted = repo.git("status", "--porcelain").lines(chomp: true)

    def commits
      excludes = refs_to_exclude
      args = ["log", "--oneline", "HEAD"]
      args += ["--not", *excludes] unless excludes.empty?
      repo.git(*args).lines(chomp: true)
    end

    private

    def repo = @repo ||= Repo.new(@path)

    def refs_to_exclude
      refs = repo.try("rev-parse", "--verify", "--quiet", "refs/heads/main") ? ["refs/heads/main"] : []
      refs + repo.git("for-each-ref", "--format=%(refname)", "refs/remotes").lines(chomp: true)
    end
  end
end
