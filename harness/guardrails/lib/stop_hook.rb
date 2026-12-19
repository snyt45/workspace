require "json"

module StopHook
  module_function

  FENCE = "```"
  LINE_BREAK = /\r\n|\n|\r/
  SPACE = /[[:space:]]/

  def input = JSON.parse(STDIN.read, symbolize_names: true)

  def now_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)

  # 例: "a\n```\nb\n```\nc" → ["a", "c"]（コードの囲みの行と中は返さない）
  def lines_outside_code(reply)
    in_code = false
    reply.split(LINE_BREAK).reject do |line|
      fence = trim(line).start_with?(FENCE)
      in_code = !in_code if fence
      fence || in_code
    end
  end

  # 理由: Claude Code は block の reason を画面にも出すので、systemMessage は1行だけにする
  def reject(summary:, headline:, details:, request:, label:, stop_hook_active:)
    return { "systemMessage" => "#{summary}\n#{details}" } if stop_hook_active

    { "systemMessage" => summary, "decision" => "block", "reason" => "#{label}#{headline}\n#{details}\n#{request}" }
  end

  def trim(text) = text.sub(/\A#{SPACE}+/, "").sub(/#{SPACE}+\z/, "")
end
