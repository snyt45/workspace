require_relative "work"
require_relative "workers"

class Gate::Abort
  def initialize(work) = @work = work

  def call
    if @work.open?
      @work.attempts.any? { it["reviewed"] } ? @work.close("abort", @work.own_change) : @work.discard
      Gate::Workers.new(@work.repo.dir).clear
    end
    puts "closed"
  end
end
