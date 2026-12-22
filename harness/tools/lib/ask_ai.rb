require "json"
require "open3"
require "shellwords"

module AskAi
  module_function

  DEFAULT_TOOLS = "Read"
  SEARCH_TOOLS = "Read,Grep,Glob"
  DEFAULT_SECONDS = 300
  SPENDING_KEYS = %w[modelUsage total_cost_usd duration_ms]
  Error = Class.new(StandardError)
  GO_ENV_KEYS = %w[ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN CLAUDE_GO].freeze
  GO_ENV_MODEL_KEY = /\AANTHROPIC_DEFAULT_\w+_MODEL\z/

  def command_with(tools, schema = nil)
    shaped = schema ? " --output-format json --json-schema #{Shellwords.escape(JSON.generate(schema))}" : ""
    "claude -p --safe-mode --model sonnet --tools #{tools}#{shaped}"
  end

  DEFAULT_COMMAND = command_with(DEFAULT_TOOLS)

  def call(prompt, seconds:, command: nil, tools: DEFAULT_TOOLS, schema: nil, label: "AI", excerpt: 200, env: {}, dir: Dir.pwd, on_spending: nil)
    command ||= command_with(tools, schema)
    output, error, status = run(command, prompt, seconds, label, env:, dir:)
    on_spending&.call(envelope_in(output).slice(*SPENDING_KEYS))
    raise Error, "#{label} call failed (#{command}): #{reason_of(output, error, excerpt)}" unless status.success?
    parse(output, label, excerpt)
  end

  def run(command, input, seconds, label, env: {}, dir: Dir.pwd)
    Open3.popen3(without_go_env(env), command, chdir: dir) do |stdin, stdout, stderr, waiter|
      writer = Thread.new { stdin.write(input) rescue nil; stdin.close rescue nil }
      out = Thread.new { stdout.read rescue "" }
      err = Thread.new { stderr.read rescue "" }
      unless waiter.join(seconds)
        Process.kill("KILL", waiter.pid)
        raise Error, "#{label} call did not finish in #{seconds.to_i}s (#{command})"
      end
      writer.join
      [out.value, err.value, waiter.value]
    end
  end

  def without_go_env(env = {})
    keys = GO_ENV_KEYS + ENV.keys.grep(GO_ENV_MODEL_KEY)
    keys.to_h { [it, nil] }.merge(env)
  end

  def parse(text, label, excerpt)
    whole = JSON.parse(text)
    raise Error, "#{label} output is not a JSON object: #{text[0, excerpt]}" unless whole.is_a?(Hash)
    return whole.fetch("structured_output", whole) unless whole["type"] == "result"
    raise Error, "#{label} gave no structured answer: #{first_line(whole["result"])[0, excerpt]}" if whole["structured_output"].nil?
    whole["structured_output"]
  rescue JSON::ParserError
    raise Error, "#{label} output is not JSON: #{text.to_s.strip[0, excerpt]}"
  end

  # 理由: claude -p --output-format json は、使用量の上限やログイン切れなどの失敗を、標準エラーでなく標準出力の result に書く
  def reason_of(output, error, excerpt)
    written = first_line(error)
    written.empty? ? first_line(envelope_in(output).fetch("result", output))[0, excerpt] : written
  end

  def envelope_in(output)
    whole = JSON.parse(output)
    whole.is_a?(Hash) && whole["type"] == "result" ? whole : {}
  rescue JSON::ParserError
    {}
  end

  def first_line(text) = text.to_s.strip.lines.first.to_s.strip
end
