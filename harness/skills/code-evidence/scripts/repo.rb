require "open3"

module Evidence
  class Repo
    class GrepFailed < StandardError; end

    attr_reader :name, :commit

    def initialize(name, path, commit)
      @name = name
      @dir = File.expand_path(path)
      @commit = commit
    end

    def commit_exists? = git("cat-file", "-e", "#{@commit}^{commit}")[1].success?

    def file_lines(path)
      out, status = git("show", "#{@commit}:#{path}")
      status.success? ? out.lines.map(&:chomp) : nil
    end

    def grep(pattern, pathspec)
      out, status, err = git("grep", "-n", "-I", "-P", "-e", pattern, @commit, "--", *pathspec)
      raise GrepFailed, "#{@name}: #{err.strip}" unless [0, 1].include?(status.exitstatus)

      out.lines.map do |line|
        _commit, path, number, = line.chomp.split(":", 4)
        "#{@name}:#{path}:#{Integer(number)}"
      end
    end

    private

    def git(*args)
      out, err, status = Open3.capture3("git", "-C", @dir, *args)
      [out.force_encoding("UTF-8"), status, err.force_encoding("UTF-8")]
    end
  end
end
