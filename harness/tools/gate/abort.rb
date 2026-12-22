require_relative "work"

class Gate::Abort
  def initialize(work) = @work = work

  def call
    return puts("closed") unless @work.open?
    @work.attempts.any? { it["reviewed"] } ? @work.close("abort", @work.own_change) : @work.discard
    puts "closed"
  end
end
