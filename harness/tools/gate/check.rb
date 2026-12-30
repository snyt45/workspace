require_relative "../review/diff_review"
require_relative "comments"
require_relative "check_progress"
require_relative "screen"
require_relative "work"
require_relative "workers"

class Gate::Check
  MAX_FAILURES = 3
  SHOWN_FILES = 3
  COLOR = /\e\[[0-9;]*m/
  APPROVE = "--approve-comments"
  CHANGED = "files changed during check (run gate check again)"

  def initialize(work)
    @work = work
    @screen = Gate::Screen.new
  end

  def call(*args)
    @passed = false
    raise Gate::Failed, "#{MAX_FAILURES} failures. ask the lead to look at the plan again, then gate abort, gate plan and gate start" if @work.failures >= MAX_FAILURES
    @approving = args.include?(APPROVE)
    @plan = @work.plan_now
    @change = @work.own_change
    @checked = @work.proof(@change)
    started_tree = @work.repo.tree_now
    passed = plan_row && files_row && checks_and_review_rows
    @changed = changed_during_check? || @changed_during_checks
    passed &&= !@changed
    @keep_passed_checks = !@changed && @work.repo.tree_now == started_tree
    @work.pass(passed ? @change : nil)
    @passed = passed
    @screen.finish(passed ? "✓ PASSED · gate ok to commit" : "✗ FAILED · #{review_failed? ? "attempt #{@work.failures + 1} of #{MAX_FAILURES}" : 'not counted'}")
    raise Gate::Failed, CHANGED if @changed
    raise Gate::Failed, "" unless passed
  ensure
    @progress&.clear
    update_workers
    @work.add_attempt(attempt) if @change
  end

  private

  def update_workers
    return unless @work.open?
    workers = Gate::Workers.new(@work.repo.dir)
    @passed ? workers.clear : workers.working
  end

  def comments = @comments ||= Gate::Comments.new(@change).call
  def review_failed? = !@review.nil? && !@review.passed?

  def changed_during_check? = @work.proof(@work.own_change) != @checked

  def plan_row
    opened = @work.plan
    return @screen.failed("plan", "plan file is gone: #{@work.plan_file}") unless @plan
    return @screen.failed("plan", "plan has missing or malformed keys: #{@plan.missing.join(', ')}") unless @plan.valid?
    return @screen.failed("plan", "title, purpose or spec changed since start (gate abort, gate plan, then gate start)") unless @plan.promise == opened.promise
    changed = %i[scope design fixes].reject { @plan.public_send(it) == opened.public_send(it) }
    @screen.rows("plan", @plan.title, *changed.map { "· #{it} changed" })
  end

  def files_row
    @change = @work.change
    outside = @change.paths.reject { @plan.in_scope?(it) }
    return @screen.failed("files", "no changes") if @change.paths.empty?
    return @screen.failed("files", "outside scope: #{outside.join(', ')}", "  ask the lead to add it to scope in the plan if it belongs to this work") unless outside.empty?
    @screen.rows("files", "#{@change.paths.size} in scope")
  rescue Gate::Failed => e
    @screen.failed("files", e.message)
  end

  def checks_and_review_rows
    @progress = Gate::CheckProgress.new(Gate::Progress.new(@screen))
    @progress.start
    review = start_review
    checked = check_rows
    @progress.done(:tests)
    @changed_during_checks = changed_during_check?
    reviewed = review_row(review)
    checked && reviewed
  end

  def start_review
    review = Review::DiffReview.new(plan: @plan, change: @change, previous: @work.previous_attempt)
    @reviewing = true
    Thread.new do
      Thread.current.report_on_exception = false
      begin
        review.call
      ensure
        @progress.done(:review)
      end
    end
  end

  def check_rows
    commented = @screen.check("comments") { [comment_problems] }
    @screen.rows("checks", *(comments & @work.approved_comments).map { "    approved: #{it}" })
    reusable = @work.passed_checks(@change)
    commands = @work.dotgate.checks(@change.paths).to_h { |command, files| [command, reusable.include?(command) ? @screen.reused(command) : @screen.check(command) { run_check(command, files) }] }
    @passed_checks = commands.select { |_, passed| passed }.keys
    untested_row
    commented && commands.values.all?
  end

  def untested_row
    return @screen.rows("checks", "– no #{Gate::Dotgate::NAME}, so no test runs") unless Gate::Dotgate.in?(@work.repo.dir)
    uncovered = @work.dotgate.uncovered(@change.paths)
    @screen.rows("checks", "– no test for #{uncovered.join(', ')}") unless uncovered.empty?
  end

  def comment_problems
    found = comments
    @work.approve_comments(found) if @approving
    found - @work.approved_comments
  end

  def run_check(command, files)
    output, status = @work.dotgate.run(command, @change.paths)
    output = output.force_encoding(Encoding::UTF_8).scrub
    return [[], [names(files), last_line(output)].compact] if status.success?
    [output.lines(chomp: true).push("exit #{status.exitstatus}"), [names(files)]]
  end

  def names(files)
    return files.join(", ") if files.size <= SHOWN_FILES
    "#{files.first(SHOWN_FILES).join(', ')} and #{files.size - SHOWN_FILES} more"
  end

  def last_line(output) = output.gsub(COLOR, "").split(/[\r\n]+/).map(&:strip).reject(&:empty?).last

  def review_row(reviewing)
    @review = reviewing.value
    return @screen.failed("review", *@review.required_lines, *@review.previous_lines) unless @review.passed?
    @screen.rows("review", "✓ pass", *@review.previous_lines, *@review.optional_lines.map { it.gsub(/\s*[\r\n]\s*/, " ") })
  rescue AskAi::Error => e
    @screen.failed("review", "review could not run: #{e.message}")
  end

  def attempt
    { "screen" => @screen.text, "approved_comments" => @work.approved_comments, "reviewed" => @reviewing == true, "failed" => review_failed?, "head" => @work.repo.head, "tree" => @change.tree, "passed_checks" => (@keep_passed_checks ? @passed_checks.to_a : []), **(@changed ? {} : @review.to_h) }
  end
end
