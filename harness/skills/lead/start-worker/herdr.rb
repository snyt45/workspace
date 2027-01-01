require "json"
require "open3"
require_relative "../../../tools/lib/herdr_app"
require_relative "../../../tools/lib/hc"
require_relative "../../../tools/lib/failure"

module StartWorker
  class Herdr
    SPLIT_TARGETS = { 1 => [0, "right"], 2 => [0, "down"], 3 => [1, "down"], 4 => [2, "down"], 5 => [3, "down"] }

    def initialize(own_terminal)
      @own_terminal = own_terminal
    end

    def find_own_space
      HerdrApp.spaces.each do |space|
        tab = own_tab(space)
        next unless tab
        return [space, tab["terminals"].find { it["terminal"] == @own_terminal }["pane"]]
      end
      raise Failure, "terminal #{@own_terminal} is not in any herdr space"
    end

    def own_tab(space) = space["tabs"].find { it["terminals"].any? { |terminal| terminal["terminal"] == @own_terminal } }

    def workers_in(space)
      tab = space["tabs"].find { HerdrApp.worker_tab?(it["name"]) }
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
      reply = if workers.empty?
        run("tab.new", "--space", space["id"], "--name", HerdrApp.worker_tab_name(space["name"]), "--argv", argv, "--focus", "false")
      else
        beside, direction = SPLIT_TARGETS.fetch(workers.size)
        run("pane.split", "--pane", workers[beside][:pane], "--direction", direction, "--argv", argv)
      end
      terminal_and_pane(reply)
    end

    def open_tab(space, name:, folder:, argv:, task:)
      terminal_and_pane(run("tab.new", "--space", space["id"], "--name", name, "--folder", folder, "--argv", argv, "--task", task, "--focus", "false"))
    end

    def rename_pane(name, pane) = run_ok?("pane.rename", "--pane", pane, "--name", name)
    def rename_tab(name, tab) = run("tab.rename", "--id", tab, "--name", name)
    def close_pane(pane) = run("pane.close", "--pane", pane)

    private

    def terminal_and_pane(reply)
      terminal = reply["terminal"]
      raise Failure, "unexpected reply from herdr-app: #{reply}" unless terminal
      [terminal, reply["pane"] || pane_of(terminal)]
    end

    def pane_of(terminal)
      found = HerdrApp.spaces.flat_map { it["tabs"] }.flat_map { it["terminals"] }.find { it["terminal"] == terminal }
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
