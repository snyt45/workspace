require_relative "work"

class Gate::Ok
  CO_AUTHOR = "Created by author with Claude Code"

  def initialize(work) = @work = work

  def call
    raise Gate::Failed, "check has not passed (run gate check)" unless @work.passed?
    change = @work.change
    raise Gate::Failed, "diff changed since check (run gate check again)" unless @work.passed_as?(change)
    @work.repo.commit(change, [@work.plan.title, @work.plan.purpose, CO_AUTHOR].join("\n\n"))
    @work.close("ok", change)
    puts "committed: #{@work.repo.git('log', '-1', '--format=%h %s').strip}"
  end
end
