require "open3"

module StartWorker
  class AgentChoice
    # 理由: 段階の値はこの表だけに置く。使用量（5h と 7d の高いほう）がこの値以上なら Go で動かす割合で、上から順に当てる
    GO_SHARE_BY_USAGE = [[90, Rational(1)], [70, Rational(2, 3)], [50, Rational(1, 3)]]

    Choice = Data.define(:agent, :reason) do
      def line = "agent #{agent} (#{reason})"
    end

    def initialize(own_terminal)
      @own_terminal = own_terminal
    end

    def call(workers)
      return Choice.new("claude-go", "CLAUDE_GO=1") if ENV["CLAUDE_GO"] == "1"
      usage = read_usage
      return Choice.new("claude", "usage unreadable") unless usage
      Choice.new(go_target(workers.size + 1, usage) > workers.count { it[:agent] == "claude-go" } ? "claude-go" : "claude", "usage #{usage}%")
    end

    private

    def go_target(people, usage)
      share = GO_SHARE_BY_USAGE.find { |from, _| usage >= from }&.last || 0
      (people * share).ceil
    end

    def read_usage
      script = File.join(Dir.home, ".claude/statusline.rb")
      output, error, status = Open3.capture3(script, "usage", @own_terminal)
      percents = output.scan(/(\d+)%/).flatten.map(&:to_i)
      return percents.max if status.success? && !percents.empty?
      warn "start-worker: could not read the usage, starting claude: #{(error.lines.first || output.lines.first).to_s.strip}"
    rescue SystemCallError => e
      warn "start-worker: could not read the usage, starting claude: #{e.message}"
    end
  end
end
