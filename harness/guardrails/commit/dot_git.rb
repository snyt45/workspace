require_relative "git_folder"

module Commit
  class DotGit
    NAME = ".git"

    def initialize(path, cwd)
      @path = path
      @cwd = cwd
    end

    def stop_reason
      return unless inside_dot_git? && gated_top?

      "#{real_path.delete_prefix("#{top}/")} is inside .git, so it is not rewritten (do not bypass gate by editing gate.json by hand)"
    end

    private

    def inside_dot_git? = parts.include?(NAME)

    def gated_top? = File.exist?(File.join(top, GitFolder::GATE_FILE))

    def top = parts[0...parts.index(NAME)].join("/")

    def parts = real_path.split("/")

    def real_path
      @real_path ||= begin
        existing = File.expand_path(@path, @cwd)
        missing = []
        until File.exist?(existing)
          missing.unshift(File.basename(existing))
          existing = File.dirname(existing)
        end
        File.join(File.realpath(existing), *missing)
      end
    end
  end
end
