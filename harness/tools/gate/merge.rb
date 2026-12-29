require "shellwords"
require_relative "../lib/worktree_list"
require_relative "progress"
require_relative "tick"
require_relative "work"

class Gate::Merge
  MERGING = "main へ取り込み中"
  TESTING = "取り込み前のテスト中"

  def initialize(work)
    @main, @dotgate, @log = work, work.dotgate, work.records.merge_log
    @progress = Gate::Progress.new
  end

  def call(branch)
    raise Gate::Failed, Gate::Dotgate::NO_BEFORE_PUSH if @dotgate.before_push_steps.empty?
    @branch = branch
    @progress.during(MERGING) { merge }
  end

  private

  def merge
    stage("start") { find_checkouts }
    stage("check") { check_ready }
    stage("rebase") { rebase_on_target }
    check_rebased unless content_checked?
    stage("merge") { fast_forward }
    Gate::Tick.new(@main.records).call(@branch, @commits)
    @dotgate.cleanup_steps.each { |command| stage(command) { run(@main.repo.dir, *Shellwords.split(command), @branch) } }
    puts "merged: #{@merged}"
  end

  def stage(name)
    yield
  rescue Gate::Failed, SystemCallError => e
    FileUtils.mkdir_p(File.dirname(@log))
    File.write(@log, e.message)
    note = " (#{@target} already has #{@merged}, worktree remains)" if @merged
    raise Gate::Failed, "merge stopped at #{name}, output: #{@log}#{note}"
  end

  def run(folder, *command) = expect_success(*Open3.capture2e(*command, chdir: folder))

  def expect_success(out, status)
    raise Gate::Failed, out unless status.success?
  end

  def find_checkouts
    main, *others = WorktreeList.parse(@main.repo.git("worktree", "list", "--porcelain"))
    raise Gate::Failed, "run it in the main checkout, on its branch" unless main.path == @main.repo.dir && main.branch
    side = others.find { it.branch == @branch } || raise(Gate::Failed, "no worktree for branch #{@branch}")
    @target = main.branch
    @side = Gate::Work.new(side.path)
  end

  def check_ready
    raise Gate::Failed, "gate is open, run gate ok first" if @side.open?
    changed = Change.new(@side.repo, from: "HEAD", tree: @side.repo.tree_now).paths
    raise Gate::Failed, "uncommitted changes: #{changed.join(', ')}" unless changed.empty?
    raise Gate::Failed, "no commits ahead of #{@target}" if @side.repo.git("rev-list", "--count", "#{@target}..HEAD").strip == "0"
  end

  def rebase_on_target
    run(@side.repo.dir, "git", "rebase", @target)
    @tested = @side.repo.head
  rescue Gate::Failed
    @side.repo.try("rebase", "--abort")
    raise
  end

  def content_checked?
    passed = @main.records.passed_on(@branch).first
    !passed.nil? && tree_of(passed["commit"]) == tree_of(@tested)
  end

  def tree_of(commit) = @side.repo.try("rev-parse", "#{commit}^{tree}")

  def check_rebased
    paths = Change.new(@side.repo, from: @target, tree: @tested).paths
    commands = @dotgate.checks(paths).keys
    return if commands.empty?
    @progress.show(TESTING)
    commands.each { |command| stage(command) { expect_success(*@dotgate.run(command, paths, at: @side.repo.dir)) } }
    @progress.show(MERGING)
  end

  def fast_forward
    find_checkouts
    before = @main.repo.head
    run(@main.repo.dir, "git", "merge", "--ff-only", *autostash_option, "-q", @tested)
    @commits = @main.repo.git("log", "--reverse", "--format=%h %s", "#{before}..#{@tested}").lines(chomp: true).map { it.split(" ", 2) }
    @merged = @main.repo.git("log", "-1", "--format=%h %s").strip
  end

  def autostash_option
    return ["--no-autostash"] if index_changed?
    check_uncommitted_fits
    ["--autostash"]
  end

  def index_changed? = @main.repo.try("diff", "--cached", "--quiet", "--ita-visible-in-index").nil?

  def check_uncommitted_fits
    uncommitted = @main.repo.git("stash", "create").strip
    return if uncommitted.empty?
    out, status = Open3.capture2e("git", "-c", "core.quotePath=false", "merge-tree", "--write-tree", "--name-only", "--no-messages",
                                  "--merge-base=HEAD", @tested, uncommitted, chdir: @main.repo.dir)
    return if status.success?
    raise Gate::Failed, out unless status.exitstatus == 1
    raise Gate::Failed, "conflict with uncommitted changes: #{out.lines(chomp: true).drop(1).join(', ')}"
  end
end
