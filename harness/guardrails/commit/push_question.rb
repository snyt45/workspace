require_relative "../lib/push"

module Commit
  class PushQuestion
    COMMITS_SHOWN = 10

    def initialize(action)
      @dir = action.dir
      @push = Push.new(action)
      @folder = @push.repo
    end

    def question
      return unless File.directory?(@dir)

      source, default = default_push
      return unless source

      commits = unsent_commits(source, default)
      [headline(source, default, commits), *commit_lines(commits.to_a)].join("\n")
    end

    private

    def headline(source, default, commits)
      "push to #{default} (#{source.empty? ? 'delete' : source} → #{remote}/#{default}, #{commits&.size || 'unknown'} commit(s))"
    end

    def commit_lines(commits)
      hidden = commits.drop(COMMITS_SHOWN).size
      commits.first(COMMITS_SHOWN).map { "- #{it}" } + (hidden.zero? ? [] : ["and #{hidden} more"])
    end

    def remote
      @remote ||= @push.remote
    end

    def default_push
      @push.destinations.each do |source, destination|
        default = defaults.find { reaches?(destination, it) }
        return [source, default] if default
      end
      nil
    end

    # 理由: git remote add で足した送り先には HEAD が無い。origin の既定ブランチと main の両方で確認を出す
    def defaults
      @defaults ||= head_of(remote) ? [head_of(remote)] : [head_of("origin"), "main"].compact.uniq
    end

    def head_of(name)
      head = @folder&.try("rev-parse", "--abbrev-ref", "#{name}/HEAD")
      head.delete_prefix("#{name}/") if head && head != "#{name}/HEAD"
    end

    def reaches?(destination, branch)
      destination == branch || (destination.include?("*") && File.fnmatch(destination, branch))
    end

    def unsent_commits(source, default)
      return [] if source.empty?

      range = source == Push::ALL_BRANCHES ? ["--branches", *@push.remote_excludes(remote)] : ["#{remote}/#{default}..#{source}"]
      @folder&.try("log", "--format=%h %s", *range)&.lines(chomp: true)
    end
  end
end
