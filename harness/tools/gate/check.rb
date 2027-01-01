require "fileutils"
require_relative "../review/diff_review"
require_relative "comments"
require_relative "progress"
require_relative "screen"
require_relative "work"
require_relative "workers"

class Gate::Check
  MAX_FAILURES = 3
  SHOWN_FILES = 3
  MAX_OUTPUT_LINES = 60
  OUTPUT_FOLDER = "gate-check"
  COLOR = /\e\[[0-9;]*m/
  APPROVE = "--approve-comments"
  CHANGED = "files changed during check (run gate check again)"

  def initialize(work)
    @work = work
    @screen = Gate::Screen.new
    @outputs = 0
  end

  def call(*args)
    FileUtils.rm_rf(output_folder)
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
    if @work.open?
      workers = Gate::Workers.new(@work.repo.dir)
      @passed ? workers.clear : workers.working
    end
    @work.add_attempt(attempt) if @change
  end

  private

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
      review.call
    ensure
      @progress.done(:review)
    end
  end

  def check_rows
    found = comments
    @work.approve_comments(found) if @approving
    commented = @screen.check("comments") { [found - @work.approved_comments] }
    @screen.rows("checks", *(found & @work.approved_comments).map { "    approved: #{it}" })
    reusable = @work.passed_checks(@change)
    commands = @work.dotgate.checks(@change.paths).to_h { |command, files| [command, reusable.include?(command) ? @screen.reused(command) : @screen.check(command) { run_check(command, files) }] }
    @passed_checks = commands.select { |_, passed| passed }.keys
    untested_row
    commented && commands.values.all?
  end

  def untested_row
    unless Gate::Dotgate.in?(@work.repo.dir)
      @screen.rows("checks", "– no #{Gate::Dotgate::NAME}, so no test runs")
      return
    end
    uncovered = @work.dotgate.uncovered(@change.paths)
    @screen.rows("checks", "– no test for #{uncovered.join(', ')}") unless uncovered.empty?
  end

  def run_check(command, files)
    output, status = @work.dotgate.run(command, @change.paths)
    output = output.force_encoding(Encoding::UTF_8).scrub
    return [[], [names(files), last_line(output)].compact] if status.success?
    [failed_lines(output, status.exitstatus), [names(files)]]
  end

  def failed_lines(output, exit_status)
    lines = output.lines(chomp: true)
    return lines.push("exit #{exit_status}") if lines.size <= MAX_OUTPUT_LINES
    path = save_output(output)
    ["… #{lines.size - MAX_OUTPUT_LINES} lines omitted", "full output: #{path}", *lines.last(MAX_OUTPUT_LINES), "exit #{exit_status}"]
  end

  def save_output(output)
    @outputs += 1
    FileUtils.mkdir_p(output_folder)
    File.join(output_folder, "check-#{@outputs}.txt").tap { File.write(it, output) }
  end

  def output_folder = File.join(@work.repo.git_dir, OUTPUT_FOLDER)

  def names(files)
    return files.join(", ") if files.size <= SHOWN_FILES
    "#{files.first(SHOWN_FILES).join(', ')} and #{files.size - SHOWN_FILES} more"
  end

  def last_line(output) = output.gsub(COLOR, "").split(/[\r\n]+/).map(&:strip).reject(&:empty?).last

  def review_row(reviewing)
    @review = reviewing.value
    return @screen.failed("review", *@review.required_lines) unless @review.passed?
    optional = @review.optional_lines.size
    @screen.rows("review", optional.zero? ? "✓ pass" : "✓ pass · #{optional} optional")
  rescue AskAi::Error => e
    @screen.failed("review", "review could not run: #{e.message}")
  end

  def attempt
    { "approved_comments" => @work.approved_comments, "reviewed" => @reviewing == true, "failed" => review_failed?, "head" => @work.repo.head, "tree" => @change.tree, "passed_checks" => (@keep_passed_checks ? @passed_checks.to_a : []), **(@changed ? {} : @review.to_h) }
  end
end
