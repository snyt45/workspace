require "shellwords"
require_relative "work"

class Gate::Merge
  def initialize(work) = (@main, @dotgate, @log = work, work.dotgate, work.records.merge_log)

  def call(*args)
    raise Gate::Failed, "usage: gate merge <branch>" unless args.size == 1
    @branch = args.first
    stage("start") { find_checkouts }
    stage("check") { check_ready }
    stage("rebase") { rebase_on_target }
    @dotgate.merge_steps.each { |command| stage(command) { run(@side.repo.dir, *Shellwords.split(command)) } }
    stage("merge") { fast_forward }
    @dotgate.cleanup_steps.each { |command| stage(command) { run(@main.repo.dir, *Shellwords.split(command), @branch) } }
    puts "merged: #{@merged}"
  end

  private

  def stage(name)
    yield
  rescue Gate::Failed, SystemCallError => e
    FileUtils.mkdir_p(File.dirname(@log))
    File.write(@log, e.message)
    note = " (#{@target} already has #{@merged}, worktree remains)" if @merged
    raise Gate::Failed, "merge stopped at #{name}, output: #{@log}#{note}"
  end

  def run(folder, *command)
    out, status = Open3.capture2e(*command, chdir: folder)
    raise Gate::Failed, out unless status.success?
  end

  def find_checkouts
    main, *others = @main.repo.git("worktree", "list", "--porcelain").split("\n\n").map { it.lines(chomp: true).to_h { |line| line.partition(" ").values_at(0, 2) } }
    raise Gate::Failed, "run it in the main checkout, on its branch" unless main["worktree"] == @main.repo.dir && main["branch"]
    raise Gate::Failed, "no @merge line in .gate, nothing to run" if @dotgate.merge_steps.empty?
    side = others.find { it["branch"] == "refs/heads/#{@branch}" }
    raise Gate::Failed, "no worktree for branch #{@branch}" unless side
    @target = main["branch"].delete_prefix("refs/heads/")
    @side = Gate::Work.new(side["worktree"])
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

  def fast_forward
    find_checkouts
    run(@main.repo.dir, "git", "merge", "--ff-only", "-q", @tested)
    @merged = @main.repo.git("log", "-1", "--format=%h %s").strip
  end
end
