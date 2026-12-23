require_relative "../../../tools/lib/hc"
require_relative "failure"

module StartWorker
  class Waiter
    SCREEN_LINES = 15
    POLL_SECONDS = 0.2

    def initialize(terminal, pane, seconds: Integer(ENV.fetch("START_WORKER_WAIT_SECONDS", "60")))
      @terminal = terminal
      @pane = pane
      @seconds = seconds
    end

    def call
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @seconds
      loop do
        detail = Hc.json("get", @terminal, "--json")
        state = detail.dig("status", "state")
        return if %w[working done].include?(state)
        problem = problem_of(detail, state, deadline)
        stalled(problem) if problem
        sleep POLL_SECONDS
      end
    end

    private

    def problem_of(detail, state, deadline)
      if detail["state"] != "live" then "ended right after it started"
      elsif state == "blocked" then "is blocked, maybe on a confirmation"
      elsif Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline then "did not start working within #{@seconds} seconds"
      end
    end

    def stalled(problem)
      raise Failure, ["#{@terminal} (#{@pane}) #{problem}. Not answered, not closed, not sent again; whether the task arrived is unknown. End of its screen:", screen_tail].join("\n")
    end

    def screen_tail
      Hc.call("read", "--lines", SCREEN_LINES.to_s, @terminal).rstrip
    rescue Hc::Failed
      ""
    end
  end
end
