require_relative "../review/diff_review"
require_relative "comments"
require_relative "screen"
require_relative "../../guardrails/confidential/scan"
require_relative "work"

class Gate::Check
  MAX_FAILURES = 3
  APPROVE = "--approve-comments"
  CHANGED = "files changed during check (run gate check again)"

  def initialize(work)
    @work = work
    @screen = Gate::Screen.new
  end

  def call(*args)
    raise Gate::Failed, "usage: gate check [#{APPROVE}]" unless (args - [APPROVE]).empty?
    raise Gate::Failed, "#{MAX_FAILURES} failures. ask the lead to look at the plan again, then gate abort and gate start" if @work.failures >= MAX_FAILURES
    @approving = args.include?(APPROVE)
    @plan = @work.plan_now
    @change = @work.own_change
    @checked = @work.proof(@change)
    passed = plan_row && files_row && check_rows && review_row
    changed = changed_during_check?
    passed &&= !changed
    @work.pass(passed ? @change : nil)
    @screen.finish(passed ? "✓ PASSED · gate ok to commit" : "✗ FAILED · #{review_failed? ? "attempt #{@work.failures + 1} of #{MAX_FAILURES}" : 'not counted'}")
    raise Gate::Failed, CHANGED if changed
    raise Gate::Failed, "" unless passed
  ensure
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
    return @screen.failed("plan", "title, purpose or spec changed since start (gate abort, then gate start)") unless @plan.promise == opened.promise
    changed = %i[scope design].reject { @plan.public_send(it) == opened.public_send(it) }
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

  def check_rows
    secrets = @screen.check("secrets") { secrets_problems }
    commented = @screen.check("comments") { comment_problems }
    @screen.rows("checks", *(comments & @work.approved_comments).map { "    approved: #{it}" })
    commands = @work.dotgate.checks(@change.paths).map { |command| @screen.check(command) { output_when_failed(command) } }
    secrets && commented && commands.all?
  end

  def comment_problems
    found = comments
    @work.approve_comments(found) if @approving
    found - @work.approved_comments
  end

  def secrets_problems
    paths = @change.paths.map { File.join(@work.repo.dir, it) }
    Confidential::Scan.new(@work.repo.dir).call("files", *paths).problems
  rescue StandardError => e
    ["could not check: #{e.message.lines.first.to_s.strip}"]
  end

  def output_when_failed(command)
    output, status = Open3.capture2e({ "GATE_FILES" => @change.paths.join("\n") }, command, chdir: @work.repo.dir)
    status.success? ? [] : output.lines(chomp: true).push("exit #{status.exitstatus}")
  end

  def review_row
    return @screen.failed("review", CHANGED) if changed_during_check?
    @reviewing = true
    @review = Review::DiffReview.new(plan: @plan, change: @change, previous: @work.previous_attempt).call
    return @screen.failed("review", *@review.required_lines, *@review.previous_lines) unless @review.passed?
    @screen.rows("review", "✓ pass", *@review.previous_lines, *@review.optional_lines.map { it.gsub(/\s*[\r\n]\s*/, " ") })
  rescue AskAi::Error => e
    @screen.failed("review", "review could not run: #{e.message}")
  end

  def attempt
    { "screen" => @screen.text, "approved_comments" => @work.approved_comments, "reviewed" => @reviewing == true, "failed" => review_failed?, "head" => @work.repo.head, "tree" => @change.tree, **@review.to_h }
  end
end
