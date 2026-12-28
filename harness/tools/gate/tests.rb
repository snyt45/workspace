require_relative "../lib/plan"
require_relative "../lib/worktree_list"
require_relative "work"

class Gate::Tests
  STEP_WIDTH = "before main".size
  CHECKED_ON_MERGE = "the check lines above, only when the content changed since gate check"

  def initialize(work)
    @repo = work.repo
    @dotgate = work.dotgate
  end

  def call = puts(Gate::Dotgate.in?(@repo.dir) ? listing : without_dotgate)

  private

  def listing = ["#{name} · #{Gate::Dotgate::NAME}", check_section, before_push_section, merge_section, uncovered_section].compact.join("\n\n")

  def without_dotgate
    <<~TEXT
      #{name} · no #{Gate::Dotgate::NAME}

      gate check runs only the comment check and the review here. No test runs.
      Add a check to #{Gate::Dotgate::NAME} to run one:
        check:
          - run: <command>
            when: <files>
    TEXT
  end

  def name = File.basename(WorktreeList.parse(@repo.git("worktree", "list", "--porcelain")).first.path)

  def files = @files ||= @repo.git("ls-files", "-z", "--deduplicate").split("\0")

  def check_section
    width = globs_by_command.keys.map(&:size).max
    rows = globs_by_command.flat_map do |command, globs|
      ["  #{command.ljust(width)}  #{count(matched(globs).size, digits: 4)}", *globs.map { "    #{it}" }]
    end
    ["gate check, when these files change", *rows].join("\n")
  end

  def globs_by_command = @globs_by_command ||= @dotgate.rules.group_by(&:last).transform_values { |rules| rules.map(&:first).uniq }

  def matched(globs) = files.select { |path| globs.any? { Plan.matches?(it, path) } }

  def count(number, digits: 0) = "#{number.to_s.rjust(digits)} #{number == 1 ? 'file' : 'files'}"

  def before_push_section
    return if @dotgate.before_push_steps.empty?
    ["gate before-push", *@dotgate.before_push_steps.map { "  #{it}" }].join("\n")
  end

  def merge_section
    return if @dotgate.before_push_steps.empty?
    steps = [["before main", CHECKED_ON_MERGE]] + @dotgate.cleanup_steps.map { ["after main", it] }
    ["gate merge", *steps.map { |time, command| "  #{time.ljust(STEP_WIDTH)}  #{command}" }].join("\n")
  end

  def uncovered_section
    uncovered = @dotgate.uncovered(files)
    return "every file has a test (#{count(files.size)})" if uncovered.empty?
    folders = uncovered.map { it.include?("/") ? "#{it[%r{\A[^/]+}]}/" : "./" }.tally.sort_by { |folder, number| [-number, folder] }
    ["no test for #{uncovered.size} of #{count(files.size)}", *folders.map { |folder, number| "  #{folder} #{number}" }].join("\n")
  end
end
