require_relative "../lib/change"
require_relative "progress"
require_relative "work"

class Gate::BeforePush
  TESTING = "push 前のテスト中"

  def initialize(work) = @work = work

  def call
    steps = @work.dotgate.before_push_steps
    raise Gate::Failed, Gate::Dotgate::NO_BEFORE_PUSH if steps.empty?
    repo = @work.repo
    commit = repo.git("rev-parse", "--short", "HEAD").strip
    uncommitted = Change.new(repo, from: "HEAD", tree: repo.tree_now).paths
    failed = Gate::Progress.new.during(TESTING) { steps.reject { system(it, chdir: repo.dir) } }
    verdict = failed.empty? ? "✓ passed" : "✗ failed: #{failed.join(', ')}"
    note = "uncommitted: #{uncommitted.join(', ')}" unless uncommitted.empty?
    puts [verdict, commit, note].compact.join(" · ")
    raise Gate::Failed, "" unless failed.empty?
  end
end
