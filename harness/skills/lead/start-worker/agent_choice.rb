require "json"
require "open3"

module StartWorker
  class AgentChoice
    CXGO_FULL = 98
    CLAUDE_MIN_REMAINING = 30

    Choice = Data.define(:agent, :reason) do
      def line = "agent #{agent} (#{reason})"
    end

    def initialize(claude:)
      @claude = claude
    end

    def call
      return Choice.new("claude", "--claude") if @claude

      usage = read_usage
      full = usage["cxgo"].select { |_, used| used >= CXGO_FULL }
      return Choice.new("claude", "cxgo が #{CXGO_FULL}% 以上: #{full.map { |label, used| "#{label} #{used.round}%" }.join(', ')}") if full.any?

      by_claude(usage["claude"])
    end

    private

    def by_claude(windows)
      unread = windows.select { |_, window| window.nil? }.keys
      return Choice.new("cxgo", "claude の使用量か戻る時刻が読めない: #{unread.join(', ')}") if unread.any?

      low = windows.any? { |_, window| remaining_of(window) < CLAUDE_MIN_REMAINING }
      return Choice.new("cxgo", "claude の残りが #{CLAUDE_MIN_REMAINING}% 未満: #{pace_text(windows, with_remaining: true)}") if low

      over = windows.any? { |_, window| window["used"] > window["elapsed"] }
      Choice.new(over ? "cxgo" : "claude", "claude の使用量が経過#{over ? 'を超えた' : '以内'}: #{pace_text(windows)}")
    end

    def remaining_of(window) = 100 - window["used"]

    def pace_text(windows, with_remaining: false)
      windows.map { |label, window| "#{label} #{pace_fields(window, with_remaining).join('/')}" }.join(", ")
    end

    def pace_fields(window, with_remaining)
      fields = ["使用#{window['used'].round}%", "経過#{window['elapsed'].round}%"]
      fields << "残り#{remaining_of(window).round}%" if with_remaining
      fields
    end

    def read_usage
      output, error, status = Open3.capture3(File.join(Dir.home, ".claude/statusline.rb"), "pace")
      return JSON.parse(output) if status.success?

      unreadable(error.lines.first.to_s.strip.then { it.empty? ? "exit #{status.exitstatus}" : it })
    rescue SystemCallError, JSON::ParserError => e
      unreadable(e.message.lines.first.to_s.strip)
    end

    def unreadable(error) = { "claude" => { "statusline.rb pace が失敗 (cxgo の枠も不明): #{error}" => nil }, "cxgo" => {} }
  end
end
