class Gate::Context
  MAX_FAILURES = 3
  COMMON_CHECKS = File.expand_path("checks", __dir__)
  HARNESS = File.expand_path("../..", __dir__)
  DOTGATE = ".gate"

  attr_reader :cwd, :repo, :state, :records, :index, :merge_log, :common_dir

  def initialize(cwd = Dir.pwd)
    @cwd = cwd
    @repo = Gate::Repo.new(Gate::Repo.top_of(cwd))
    git_dir = @repo.git("rev-parse", "--absolute-git-dir").strip
    @common_dir = @repo.git("rev-parse", "--path-format=absolute", "--git-common-dir").strip
    @state = Gate::State.new(File.join(git_dir, "gate.json"))
    @records = Gate::Records.new(File.join(@common_dir, "gate", "log.jsonl"))
    @index = File.join(git_dir, "gate-index")
    @merge_log = File.join(@common_dir, "gate", "merge.log")
  end

  def build_check(screen, approve_comments: false)
    dotgate = File.join(@repo.dir, DOTGATE)
    table = Gate::CheckTable.new(common: File.read(COMMON_CHECKS, encoding: "UTF-8"), dotgate: File.file?(dotgate) ? File.read(dotgate, encoding: "UTF-8") : nil, harness: HARNESS)
    Gate::Check.new(state: @state, repo: @repo, records: @records, screen:, table:, failures:, limit: MAX_FAILURES, approve_comments:)
  end

  def failures = @state.attempts.count { it["failed"] } + @records.failures(@state.plan["text"])
  def start_plan = Plan.read(@state.plan["text"])

  def keep_record(outcome, paths, commit)
    @records.add(outcome:, commit:, plan: @state.plan["text"], plan_file: @state.plan["file"], base: @state.base, files: paths, attempts: @state.attempts, branch: branch, worktree: @repo.dir)
    @state.delete
  end

  def branch = @repo.git("branch", "--show-current").strip
end
