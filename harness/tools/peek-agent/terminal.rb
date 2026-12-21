require "json"
require "open3"
require_relative "failed"

module PeekAgent
  Terminal = Data.define(:address, :hc_name, :name, :status, :status_ms, :status_msg, :title, :space, :role) do
    def since = status_ms ? Time.now.to_f - status_ms / 1000.0 : nil

    def what = status == "done" && !status_msg.to_s.empty? ? status_msg.to_s : title.to_s
  end

  class Terminals
    def initialize(own_address: ENV["HC_TERMINAL_ID"])
      @own_address = own_address
    end

    def live
      summaries = hc_json("ls", "--json").fetch("terminals").select { shown?(it) }
      # 理由: hc ls の要約には札の name と title が無いので、1つずつ hc get で読む
      terminals = summaries.map { terminal_of(it.merge(detail_of(it))) }
      raise Failed, "no live terminal to look at" if terminals.empty?
      leads_first(terminals)
    end

    def find(query)
      live.find { [it.address, it.hc_name, it.name].include?(query) } || raise(Failed, "no live terminal called #{query}")
    end

    private

    def shown?(summary)
      summary["state"] == "live" && summary["address"] != @own_address && summary["agent"] == "claude-code"
    end

    def detail_of(summary)
      detail = hc_json("get", summary["address"], "--json")
      detail.slice("labels", "title", "status_ms").merge("status_msg" => detail.dig("status", "msg"))
    end

    def terminal_of(raw)
      space, tab = raw["where"].to_s.split(" / ", 2).then { [it.first.to_s, it[1].to_s] }
      Terminal.new(address: raw["address"], hc_name: raw["name"], name: raw.dig("labels", "name") || raw["name"], status: raw["status"], status_ms: raw["status_ms"],
                   status_msg: raw["status_msg"], title: raw["title"], space:, role: role_of(tab))
    end

    # where は "<space> / <タブ名>"。space はリポジトリのフォルダ名など
    def role_of(tab)
      case tab
      when "lead" then "lead"
      when /\Aworkers\b/ then "worker"
      else "-"
      end
    end

    # 生きている端末から、自分自身を除いて、リードを先頭に、その下に同じ space の作業者を並べる（リードのいない space の作業者は最後）
    def leads_first(terminals)
      lead_spaces = terminals.select { it.role == "lead" }.map(&:space).uniq
      terminals.sort_by.with_index { |terminal, index| [lead_spaces.index(terminal.space) || lead_spaces.size, terminal.role == "lead" ? 0 : 1, index] }
    end

    def hc_json(*args)
      output, status = Open3.capture2("hc", *args)
      raise Failed, "hc #{args.first} failed" unless status.success?
      JSON.parse(output)
    end
  end
end
