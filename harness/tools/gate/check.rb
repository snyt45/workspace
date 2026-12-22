require "tempfile"

class Gate
  class Check
    SPEC_CHANGES = File.expand_path("spec_changes", __dir__)
    REVIEW = File.expand_path("../review/review", __dir__)
    CRITERIA = File.expand_path("../../acceptance-criteria.yml", __dir__)
    COMMENT_CHECK = "tools/review/check-comments"
    COMMENT_LINE = /\A.+:\d+（.*）\z/

    def initialize(state:, repo:, records:, screen:, table:, failures:, limit:, approve_comments: false)
      @state = state
      @repo = repo
      @records = records
      @screen = screen
      @table = table
      @failures, @limit = failures, limit
      @approve_comments = approve_comments
      @review = { "reviewed" => false, "failed" => false }
    end

    def call
      started = clock
      checked = fingerprint(paths)
      passed = plan_stage && files_stage && checks_stage && review_stage(checked)
      changed = fingerprint(paths) != checked
      passed &&= !changed
      @state.pass(passed ? checked : nil)
      outcome = @review["failed"] ? "attempt #{@failures + 1} of #{@limit}" : "not counted"
      @screen.finish(passed ? "✓ PASSED · gate ok to commit" : "✗ FAILED · #{outcome}", clock - started)
      raise Failed, "files changed during check (run gate check again)" if changed
      raise Failed, "" unless passed
    end

    def attempt = { "screen" => @screen.text, "approved_comments" => @state.approved_comments }.merge(@review)

    def fingerprint(changed) = fingerprint_of_tree(@repo.tree(@state.base, changed))

    def fingerprint_of_tree(tree) = Digest::SHA256.hexdigest([tree, live_text, @table.dotgate, @table.common].to_json)

    private

    def paths = @repo.own_paths(@state.carried)

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def live_text = File.file?(@state.plan["file"]) ? File.read(@state.plan["file"], encoding: "UTF-8") : nil

    def start_plan = Plan.read(@state.plan["text"])

    def live_plan = Plan.read(live_text.to_s)

    def scope_plan = live_plan.valid? ? live_plan : start_plan

    def plan_stage
      @screen.row("plan", start_plan.title)
      (plan_changes.map { "· #{it}" } + plan_problems.map { "✗ #{it}" }).each { @screen.row(nil, it) }
      plan_problems.empty?
    end

    def plan_changes
      return [] if live_text.nil? || live_text == @state.plan["text"] || !live_plan.valid?
      changes = []
      changes << "scope changed" unless live_plan.scope == start_plan.scope
      changes << "design changed" unless live_plan.design == start_plan.design
      changes.empty? ? ["plan file changed"] : changes
    end

    def plan_problems
      return ["plan file is gone: #{@state.plan['file']}"] unless live_text
      return ["plan has missing or malformed keys: #{live_plan.missing.join(', ')}"] unless live_plan.valid?
      Records.plan_key(live_text) == Records.plan_key(@state.plan["text"]) ? [] : ["title, purpose or spec changed since start (gate abort, then gate start)"]
    end

    def files_stage
      outside = paths.reject { scope_plan.in_scope?(it) }
      found = []
      found << "HEAD moved (start #{@state.base[0, 7]}, now #{@repo.head[0, 7]})" unless @repo.head == @state.base
      found << "touched carried-in files: #{@repo.touched(@state.carried).join(', ')}" unless @repo.touched(@state.carried).empty?
      found << "outside scope: #{outside.join(', ')}" unless outside.empty?
      found << "no changes" if paths.empty?
      changes, broken = found.empty? ? spec_changes : [[], nil]
      found << broken if broken
      if found.empty?
        @screen.row("files", "#{paths.size} in scope")
        changes.each { @screen.row(nil, it) }
        return true
      end
      found.each_with_index { |text, index| @screen.row(index.zero? ? "files" : nil, "✗ #{text}") }
      @screen.row(nil, "  ask the lead to add it to scope in the plan if it belongs to this work") unless outside.empty?
      false
    end

    def spec_changes
      out, err, status = Open3.capture3({ "GATE_FILES" => paths.join("\n") }, SPEC_CHANGES, chdir: @repo.dir)
      [out.lines(chomp: true), (status.success? ? nil : "spec_changes failed: #{err.strip.lines.first.to_s.strip}")]
    end

    def checks_stage
      if @table.old_review_line?
        @screen.row("checks", "✗ .gate has an old @review line (review is always called now; remove the line)")
        return false
      end
      @table.entries(paths).each_with_index.map { |entry, index| run(entry, index.zero? ? "checks" : nil) }.all?
    end

    def run(entry, label)
      started = clock
      output, status = Open3.capture2e({ "GATE_FILES" => paths.join("\n") }, entry.command, chdir: @repo.dir)
      passed, details = comment_check?(entry) ? comment_outcome(output, status) : [status.success?, status.success? ? [] : output.lines(chomp: true)]
      @screen.row(label, "#{passed ? '✓' : '✗'} #{entry.name}", clock - started)
      details.each { @screen.row(nil, "    #{it}") }
      passed
    end

    def comment_check?(entry) = entry.name == COMMENT_CHECK

    def comment_outcome(output, status)
      return approve_or_block([]) if status.success?
      comments = output.lines(chomp: true).reject(&:empty?)
      return [false, comments] if comments.empty? || !comments.all? { COMMENT_LINE.match?(it) }
      approve_or_block(comments)
    end

    def approve_or_block(comments)
      if @approve_comments
        @state.approve_comments(comments)
        return [true, comments.map { "approved: #{it}" }]
      end
      blocked = comments.reject { @state.approved_comments.include?(it) }
      [blocked.empty?, blocked]
    end

    def review_stage(checked)
      tree = @repo.tree(@state.base, paths)
      unless fingerprint_of_tree(tree) == checked
        @screen.row("review", "✗ files changed during check (run gate check again)")
        return false
      end
      previous = @records.previous_round(file: @state.plan["file"], base: @state.base, attempts: @state.attempts)
      Tempfile.create("gate-review") do |result|
        out, err, status = run_review(result.path, previous, tree)
        @review["reviewed"] = true
        @review["failed"] = status.exitstatus == 1
        return @screen.row("review", "✗ review could not run: #{err.strip.lines.first.to_s.strip}") unless [0, 1].include?(status.exitstatus)
        data = (JSON.parse(File.read(result.path, encoding: "UTF-8")) rescue nil)
        return @screen.row("review", "✗ review could not run: no review result") unless data
        @review.merge!(data)
        passed = review_lines(out, status.success? ? "✓" : "✗")
        previous_lines
        passed
      end
    end

    def run_review(result, previous, tree)
      command = [REVIEW, "--plan", @state.plan["file"], "--criteria", CRITERIA, "--base", @state.base, "--save-result", result]
      @review["plan"], @review["tree"] = live_text, tree
      return capture_review(command) unless previous
      Tempfile.create("gate-previous") do |file|
        file.write(JSON.generate(previous.slice("findings", "decisions", "previous", "plan", "tree")))
        file.flush
        return capture_review(command + ["--previous", file.path])
      end
    end

    def capture_review(command) = Open3.capture3({ "GATE_FILES" => paths.join("\n") }, *command, chdir: @repo.dir)

    def previous_lines
      Array(@review["previous"]).grep(Hash).each do |item|
        @screen.row(nil, "previous finding #{item['finding']} (#{item['file']}:#{item['line']}) #{item['fixed'] ? 'fixed' : 'not fixed'}: #{item['text']} (#{item['reason']})")
      end
    end

    def review_lines(text, mark)
      lines = text.lines(chomp: true).reject(&:empty?)
      (lines.empty? ? ["pass"] : lines).each_with_index { |line, index| @screen.row(index.zero? ? "review" : nil, "#{mark} #{line}") }
      mark == "✓"
    end
  end
end
