require "json"
require "open3"
require "shellwords"

module AskAi
  module_function

  DEFAULT_TOOLS = "Read"
  DEFAULT_SECONDS = 300
  Error = Class.new(StandardError)

  def command_with(tools, schema = nil)
    shaped = schema ? " --output-format json --json-schema #{Shellwords.escape(JSON.generate(schema))}" : ""
    "claude -p --safe-mode --model sonnet --tools #{tools}#{shaped}"
  end

  DEFAULT_COMMAND = command_with(DEFAULT_TOOLS)

  def call(prompt, seconds:, command: nil, tools: DEFAULT_TOOLS, schema: nil, label: "AI", excerpt: 200)
    command ||= command_with(tools, schema)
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
    whole = JSON.parse(text.strip.sub(/\A```(?:json)?\n/, "").sub(/\n```\z/, ""))
    raise Error, "#{label} の出力が JSON の物でない: #{text[0, excerpt]}" unless whole.is_a?(Hash)
    whole.fetch("structured_output", whole)
  rescue JSON::ParserError
    json_objects(text).last or raise Error, "#{label} の出力が JSON でない: #{text.to_s.strip[0, excerpt]}"
  end

  def json_objects(text)
    lines = text.to_s.strip.lines
    found = []
    from = 0
    while from < lines.size
      to = lines[from].start_with?("{") && (lines.size - 1).downto(from).find { |last| json_object(lines[from..last].join) }
      found << json_object(lines[from..to].join) if to
      from = (to || from) + 1
    end
    found
  end

  def json_object(text)
    json = JSON.parse(text.gsub(/\\(["\\\/bfnrt]|u\h{4})|\\/) { $1 ? $& : "\\\\" })
    json if json.is_a?(Hash)
  rescue JSON::ParserError
    nil
  end
end
