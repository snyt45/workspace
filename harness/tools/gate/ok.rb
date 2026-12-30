require_relative "work"
require_relative "worker_terminal"
require_relative "workers"

class Gate::Ok
  CO_AUTHOR = "Created by author with Claude Code"

  def initialize(work) = @work = work

  def call
    raise Gate::Failed, "only the lead commits; report to the lead and ask the lead to run gate ok" if Gate::WorkerTerminal.new.worker?
    raise Gate::Failed, "check has not passed (run gate check)" unless @work.passed?
    change = @work.change
    raise Gate::Failed, "diff changed since check (run gate check again)" unless @work.passed_as?(change)
    fixes = @work.resolved_fixes
    @work.repo.commit(change, [@work.plan.title, @work.plan.purpose, CO_AUTHOR].join("\n\n"))
    @work.close("ok", change, fixes:)
    Gate::Workers.new(@work.repo.dir).clear
    puts "committed: #{@work.repo.git('log', '-1', '--format=%h %s').strip}"
  end
end
