require "open3"
require_relative "failure"
require_relative "shell"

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
        detail = Shell.hc_json("get", @terminal, "--json")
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
      screen, status = Open3.capture2("hc", "read", "--lines", SCREEN_LINES.to_s, @terminal)
      tail = status.success? ? screen.rstrip : ""
      raise Failure, ["#{@terminal} (#{@pane}) #{problem}. Not answered, not closed, not sent again; whether the task arrived is unknown. End of its screen:", tail].join("\n")
    end
  end
end
