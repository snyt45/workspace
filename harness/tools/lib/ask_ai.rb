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
    raise Error, "#{label} call failed (#{command}): #{error.strip.lines.first.to_s.strip}" unless status.success?
    parse(output, label, excerpt)
  end

  def run(command, input, seconds, label)
    Open3.popen3(command) do |stdin, stdout, stderr, waiter|
      writer = Thread.new { stdin.write(input) rescue nil; stdin.close rescue nil }
      out = Thread.new { stdout.read }
      err = Thread.new { stderr.read }
      unless waiter.join(seconds)
        Process.kill("KILL", waiter.pid)
        raise Error, "#{label} call did not finish in #{seconds.to_i}s (#{command})"
      end
      writer.join
      [out.value, err.value, waiter.value]
    end
  end

  def parse(text, label, excerpt)
    whole = JSON.parse(text)
    raise Error, "#{label} output is not a JSON object: #{text[0, excerpt]}" unless whole.is_a?(Hash)
    whole.fetch("structured_output", whole)
  rescue JSON::ParserError
    raise Error, "#{label} output is not JSON: #{text.to_s.strip[0, excerpt]}"
  end

  # 例: AskAi.list_of(:findings, text: AskAi::TEXT) => 答えの形（JSON Schema）。call の schema: に渡す
  TEXT = { type: "string" }
  WHOLE = { type: "integer" }
  YES_NO = { type: "boolean" }

  def record(**fields) = { type: "object", properties: fields, required: fields.keys }
  def list_of(name, **fields) = record(name => { type: "array", items: record(**fields) })
end
