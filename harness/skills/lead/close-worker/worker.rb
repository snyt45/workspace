require_relative "../../../tools/lib/hc"
require_relative "../../../tools/lib/failure"

module CloseWorker
  Worker = Data.define(:address, :name, :lead, :task, :folder, :state, :status) do
    def label = "#{name} (#{address})"
    def running? = state == "live" && %w[working blocked].include?(status)
  end

  class Finder
    def initialize(query, own_terminal:)
      @query, @own_terminal = query, own_terminal
    end

    def call
      summary = by_address(@query) || by_name(@query)
      raise Failure, "no terminal named #{@query}" unless summary
      detail = Hc.json("get", summary["address"], "--json")
      labels = detail["labels"] || {}
      Worker.new(address: summary["address"], name: labels["name"] || summary["address"], lead: labels["lead"], task: labels["task"],
                 folder: labels["folder"], state: detail["state"], status: detail.dig("status", "state"))
    end

    private

    def by_address(address) = terminals.find { it["address"] == address }

    def by_name(name)
      pick(terminals("--label", "name=#{name}", "--label", "lead=#{@own_terminal}")) || pick(terminals("--label", "name=#{name}"))
    end

    def pick(found) = found.find { it["state"] == "live" } || found.first

    def terminals(*args) = Hc.json("ls", "--all", "--json", *args).fetch("terminals")
  end
end
