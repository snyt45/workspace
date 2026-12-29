require_relative "../lib/change"
require_relative "progress"
require_relative "work"

class Gate::BeforePush
  TESTING = "push 前のテスト中"

  def initialize(work)
    @repo = work.repo
    @dotgate = work.dotgate
    @progress = Gate::Progress.new
  end

  def call
    raise Gate::Failed, Gate::Dotgate::NO_BEFORE_PUSH if @dotgate.before_push_steps.empty?
    commit = @repo.git("rev-parse", "--short", "HEAD").strip
    uncommitted = Change.new(@repo, from: "HEAD", tree: @repo.tree_now).paths
    failed = @progress.during(TESTING) { @dotgate.before_push_steps.reject { system(it, chdir: @repo.dir) } }
    verdict = failed.empty? ? "✓ passed" : "✗ failed: #{failed.join(', ')}"
    note = "uncommitted: #{uncommitted.join(', ')}" unless uncommitted.empty?
    puts [verdict, commit, note].compact.join(" · ")
    raise Gate::Failed, "" unless failed.empty?
  end
end
