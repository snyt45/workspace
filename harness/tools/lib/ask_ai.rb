require "json"
require "open3"

module AskAi
  module_function

  DEFAULT_TOOLS = "Read"
  DEFAULT_SECONDS = 300
  Error = Class.new(StandardError)

  def command_with(tools) = "claude -p --safe-mode --model sonnet --tools #{tools}"

  DEFAULT_COMMAND = command_with(DEFAULT_TOOLS)

  def call(prompt, seconds:, command: nil, tools: DEFAULT_TOOLS, label: "AI", excerpt: 200)
    command ||= command_with(tools)
    output, error, status = run(command, prompt, seconds, label)
    raise Error, "#{label} の呼び出しが失敗（#{command}）: #{error.strip.lines.first.to_s.strip}" unless status.success?
    parse(output, label, excerpt)
  end

  def run(command, input, seconds, label)
    Open3.popen3(command) do |stdin, stdout, stderr, waiter|
      writer = Thread.new { stdin.write(input) rescue nil; stdin.close rescue nil }
      out = Thread.new { stdout.read }
      err = Thread.new { stderr.read }
      unless waiter.join(seconds)
        Process.kill("KILL", waiter.pid)
        raise Error, "#{label} の呼び出しが #{seconds.to_i}秒で終わらなかった（#{command}）"
      end
      writer.join
      [out.value, err.value, waiter.value]
    end
  end

  def parse(text, label, excerpt)
    json = JSON.parse(text.strip.sub(/\A```(?:json)?\n/, "").sub(/\n```\z/, ""))
    raise Error, "#{label} の出力が JSON の物でない: #{text[0, excerpt]}" unless json.is_a?(Hash)
    json
  rescue JSON::ParserError
    raise Error, "#{label} の出力が JSON でない: #{text.to_s.strip[0, excerpt]}"
  end
end
