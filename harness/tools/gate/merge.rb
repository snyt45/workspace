class Gate::Merge
  USAGE = "usage: gate merge <branch>"
  STAGES = [
    ["start", :find_checkouts],
    ["check", :check_ready],
    ["rebase", :rebase_on_main],
  ]

  def initialize(context) = (@repo, @log = context.repo, context.merge_log)

  def call(*args)
    return puts(USAGE) if args.size == 1 && %w[-h --help].include?(args.first)
    raise Gate::Failed, USAGE unless args.size == 1
    @branch = args.first
    STAGES.each { |stage, step| run_stage(stage) { send(step) } }
    table.merge_steps.each { |command| run_stage(command) { run(@worktree, *Shellwords.split(command)) } }
    run_stage("merge") { fast_forward_main }
    table.cleanup_steps.each { |command| run_stage(command) { run(@repo.dir, *Shellwords.split(command), @branch) } }
    puts "merged: #{@merged}"
  end

  private

  def run_stage(stage)
    yield
  rescue Gate::Failed, SystemCallError => e
    note = @merged ? " (#{@target} already has #{@merged}, worktree remains)" : ""
    raise Gate::Failed, "merge stopped at #{stage}, output: #{save_output(e.message)}#{note}"
  end

  def save_output(output)
    FileUtils.mkdir_p(File.dirname(@log))
    File.write(@log, output)
    @log
  end

  def table
    @table ||= begin
      file = File.join(@repo.dir, Gate::Context::DOTGATE)
      Gate::CheckTable.new(dotgate: File.file?(file) ? File.read(file, encoding: "UTF-8") : nil)
    end
  end

  def run(folder, *command)
    out, status = Open3.capture2e(*command, chdir: folder)
    raise Gate::Failed, out unless status.success?
    out
  end

  def find_checkouts
    main, *others = @repo.git("worktree", "list", "--porcelain").split("\n\n").map { it.lines(chomp: true).to_h { |line| line.partition(" ").values_at(0, 2) } }
    raise Gate::Failed, "run it in the main checkout, on its branch" unless main["worktree"] == @repo.dir && main["branch"]
    @target = main["branch"].delete_prefix("refs/heads/")
    worktree = others.find { it["branch"] == "refs/heads/#{@branch}" }
    raise Gate::Failed, "no worktree for branch #{@branch}" unless worktree
    @worktree = worktree["worktree"]
    raise Gate::Failed, "no @merge line in .gate, nothing to run" if table.merge_steps.empty?
  end

  def check_ready
    raise Gate::Failed, "gate is open, run gate ok first" if Gate::Context.new(@worktree).state.open?
    changed = run(@worktree, "git", "status", "--porcelain", "--untracked-files=normal").lines(chomp: true)
    raise Gate::Failed, "uncommitted changes: #{changed.map { it[3..] }.join(', ')}" unless changed.empty?
    raise Gate::Failed, "no commits ahead of #{@target}" if run(@worktree, "git", "rev-list", "--count", "#{@target}..HEAD").strip == "0"
  end

  def rebase_on_main
    run(@worktree, "git", "rebase", @target)
    @tested = run(@worktree, "git", "rev-parse", "HEAD").strip
  rescue Gate::Failed
    Open3.capture2e("git", "rebase", "--abort", chdir: @worktree)
    raise
  end

  def fast_forward_main
    find_checkouts
    run(@repo.dir, "git", "merge", "--ff-only", "-q", @tested)
    @merged = @repo.git("log", "-1", "--format=%h %s").strip
  end
end
