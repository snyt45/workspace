require_relative "../lib/push"

module Commit
  class PushQuestion
    def initialize(action)
      @dir = action.dir
      @push = Push.new(action)
      @folder = @push.repo
    end

    def question
      return unless File.directory?(@dir)

      source, default = default_push
      return unless source

      "push to #{default} (#{source.empty? ? 'delete' : source} → #{remote}/#{default}, #{unsent_count(source, default)} commit(s))"
    end

    private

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

    def unsent_count(source, default)
      return "0" if source.empty?

      range = source == Push::ALL_BRANCHES ? ["--branches", *@push.remote_excludes(remote)] : ["#{remote}/#{default}..#{source}"]
      @folder&.try("rev-list", "--count", *range) || "unknown"
    end
  end
end
