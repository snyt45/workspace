require_relative "checks"
require_relative "workers"

module LeadStart
  class Cli
    SECTIONS = [
      ["残っている作業", :plans], ["送っていないコミット", :unpushed],
      ["作業者", :workers], ["分けた場所", :worktrees], ["使用量", :usage]
    ].freeze

    def initialize(_args, own_terminal: ENV["HC_TERMINAL_ID"].to_s, out: $stdout)
      @own_terminal = own_terminal
      @out = out
    end

    def call
      passed = SECTIONS.map do |title, name|
        lines, ok = section(name)
        @out.puts "## #{title}", *lines, ""
        ok
      end
      passed.all? ? 0 : 1
    end

    private

    def section(name)
      name == :workers ? Workers.new(own_terminal: @own_terminal).call : Checks.public_send(name)
    rescue StandardError => e
      [[e.message.lines.map(&:strip).find { !it.empty? } || e.class.name], false]
    end
  end
end
