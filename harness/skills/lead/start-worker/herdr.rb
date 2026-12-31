require "json"
require "open3"
require_relative "../../../tools/lib/hc"
require_relative "failure"

module StartWorker
  class Herdr
    SPLIT_TARGETS = { 1 => [0, "right"], 2 => [0, "down"], 3 => [1, "down"], 4 => [2, "down"], 5 => [3, "down"] }

    def initialize(own_terminal)
      @own_terminal = own_terminal
    end

    def find_own_space
      spaces.each do |space|
        space["tabs"].each do |tab|
          tab["terminals"].each { |terminal| return [space, terminal["pane"]] if terminal["terminal"] == @own_terminal }
        end
      end
      raise Failure, "terminal #{@own_terminal} is not in any herdr space"
    end

    def workers_in(space)
      tab = space["tabs"].find { it["name"].start_with?("workers") }
      return [] unless tab
      terminals = tab["terminals"].map do |terminal|
        detail = Hc.json("get", terminal["terminal"], "--json")
        { pane: terminal["pane"], terminal: terminal["terminal"], created: detail["created_ms"],
          name: detail.dig("labels", "name") || terminal["terminal"], task: detail.dig("labels", "task"),
          worktree: detail.dig("labels", "worktree"), status: detail.dig("status", "state") || detail["state"] }
      end
      terminals.sort_by { it[:created] }
    end

    def start(space, workers, argv)
      if workers.empty?
        reply = run("tab.new", "--space", space["id"], "--name", "workers #{space["name"]}", "--argv", argv, "--focus", "false")
      else
        beside, direction = SPLIT_TARGETS.fetch(workers.size)
        reply = run("pane.split", "--pane", workers[beside][:pane], "--direction", direction, "--argv", argv)
      end
      terminal = reply["terminal"]
      raise Failure, "unexpected reply from herdr-app: #{reply}" unless terminal
      [terminal, reply["pane"] || pane_of(terminal)]
    end

    def rename_pane(name, pane) = run_ok?("pane.rename", "--pane", pane, "--name", name)

    private

    def spaces
      output, status = Open3.capture2("herdr-app", "ls")
      raise Failure, "herdr-app ls failed" unless status.success?
      listing = JSON.parse(output)
      raise Failure, "herdr-app ls has no spaces. Restart herdr-app and try again" unless listing
      listing.fetch("spaces")
    end

    def pane_of(terminal)
      found = spaces.flat_map { it["tabs"] }.flat_map { it["terminals"] }.find { it["terminal"] == terminal }
      raise Failure, "started #{terminal}, but its pane is not in herdr-app ls. #{terminal} is left running" unless found&.dig("pane")
      found["pane"]
    end

    def run(*words)
      output, error, status = Open3.capture3("herdr-app", "do", *words)
      reply = JSON.parse(output) rescue {}
      raise Failure, "herdr-app do #{words.first} failed: #{reply['error'] || error.strip}" unless status.success?
      reply
    end

    def run_ok?(*words)
      _, _, status = Open3.capture3("herdr-app", "do", *words)
      status.success?
    end
  end
end
