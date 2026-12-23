#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "open3"
require "tmpdir"

CONTEXT_LIMIT = 200_000
CONTEXT_MARKS = [CONTEXT_LIMIT, 150_000, 100_000].freeze
CONTEXT_JUMP = 20_000
OVER_LIMIT_TEXT = "会話が#{CONTEXT_LIMIT / 10_000}万トークンを超えている"
HANDOVER = "リードなら handoff スキルを呼び、ほかは区切りのいい所で新しい会話にする"

USAGE = <<~TEXT
  statusline - the status line of Claude Code: model │ ctx │ 5h │ 7d, each field "name bar N%"; the layout (rows, bar width) shrinks to fit the hc terminal width (see LAYOUTS)
  usage: statusline.rb                      print the line from the JSON Claude Code passes on stdin
         statusline.rb usage [<terminal>]   print "5h 47% 7d 56%" read from the status line on the hc screen
                                            (default $HC_TERMINAL_ID; a 5h or 7d field Claude Code did not show reads as 0%;
                                            one cut off at the edge of the screen is an error: exit 1, "7d ?" on stderr)
         statusline.rb context [<transcript>] print "context <tokens> <over|within> <limit>": the input tokens of the last reply
                                            (0 right after a compaction, until the next reply)
         statusline.rb reply-tokens         Stop hook: from the hook JSON on stdin, print a systemMessage
                                            "tokens: this reply 182.0k (94% cached) · total 9.2M (96% cached) · context 150.0k" (subagents not counted),
                                            with a request to hand over when the context is over #{CONTEXT_LIMIT} tokens;
                                            an unreadable transcript prints nothing and exits 0
         statusline.rb context-notice       UserPromptSubmit hook: from the hook JSON on stdin, over #{CONTEXT_LIMIT} tokens print
                                            additionalContext that tells the AI to hand over (the prompt is not blocked);
                                            otherwise, or with an unreadable transcript, print nothing and exit 0
       statusline.rb tool-notice          PostToolBatch hook: from the hook JSON on stdin, print additionalContext when the context first
                                          passed #{CONTEXT_MARKS.reverse.join(" / ")} tokens, or grew by #{CONTEXT_JUMP} or more since the previous
                                          tool call; inside a subagent, or with an unreadable transcript, print nothing and exit 0
       statusline.rb pace                 print JSON for start-worker: claude {used, elapsed} percents per window (null when unreadable)
                                          and the cxgo percents saved within the last hour
TEXT

BLOCKS = " ▏▎▍▌▋▊▉█"
EMPTY = "░"
# 形の表: 上から試し、端末の幅に入る最初の形を使う（上ほど広い）。rows は段数、main / system は棒のマス数（nil は数字だけ）。
# main は 1 段目（モデル・ctx・5h・7d）、system は cpu・mem・disk。幅が取れないときは先頭、どれも入らなければ末尾
LAYOUTS = [
  { rows: 1, main: 10, system: 10 },
  { rows: 1, main: 5, system: 5 },
  { rows: 1, main: 5, system: nil },
  { rows: 1, main: nil, system: nil },
  { rows: 2, main: 5, system: 5 },
  { rows: 2, main: nil, system: nil }
].freeze
BAR_CHARS = BLOCKS + EMPTY
SEP = "│"
RESET = "\e[0m"
DIM = "\e[2m"
CTX_PLACE = %w[context_window]
USAGE_LABELS = %w[5h 7d]
MAIN_LABELS = %w[ctx 5h 7d].freeze
SYSTEM_LABELS = %w[cpu mem disk].freeze
DISPLAY_ORDER = MAIN_LABELS + SYSTEM_LABELS
SHOWN_AFTER = USAGE_LABELS.to_h { |label| [label, DISPLAY_ORDER.drop(DISPLAY_ORDER.index(label) + 1)] }
UNREADABLE = "?"
DISK = "/System/Volumes/Data"
SYSTEM_CACHE = File.join(Dir.tmpdir, "statusline-system.json")
SYSTEM_TTL = 5
TOKEN_FIELDS = %w[input_tokens cache_creation_input_tokens cache_read_input_tokens output_tokens].freeze
CACHE_INPUT_FIELDS = TOKEN_FIELDS - ["output_tokens"]
CACHE_READ = "cache_read_input_tokens"
REPLY_WAIT_SECONDS = 2
# 理由: 道具のたびに待つので短くする。待っても記録に無い回は知らせない
TOOL_WAIT_SECONDS = 0.5

Transcript = Struct.new(:totals, :context, :reply, :answered, :tool_replies)
ToolReply = Struct.new(:context, :tool_ids)

TranscriptError = Class.new(StandardError)

module ClaudeSubscription
  PLACES = { "5h" => %w[rate_limits five_hour], "7d" => %w[rate_limits seven_day] }
  CACHE = File.join(Dir.tmpdir, "statusline-claude-limits.json")
  WINDOW_SECONDS = { "5h" => 5 * 3600, "7d" => 7 * 86_400 }

  def self.limits(status) = PLACES.filter_map { |label, place| (percent = status.dig(*place, "used_percentage")) && [label, percent] }.to_h

  # 理由: 止まっていた会話の古い値で戻さないよう、戻る時刻が後の方、同じなら使用量の多い方を残す。渡されない枠は前の値が残る
  def self.remember(status)
    windows = status["rate_limits"] or return
    newest = remembered.merge(windows) { |_, *both| both.max_by { [it["resets_at"].to_i, it["used_percentage"].to_f] } }
    temporary = "#{CACHE}.#{Process.pid}"
    File.write(temporary, JSON.generate(newest))
    File.rename(temporary, CACHE)
  rescue SystemCallError
    nil
  end

  def self.remembered
    JSON.parse(File.read(CACHE))
  rescue SystemCallError, JSON::ParserError
    {}
  end

  def self.pace(now)
    saved = remembered
    PLACES.to_h do |label, (_, window)|
      used, resets_at = saved[window]&.values_at("used_percentage", "resets_at")
      next [label, nil] unless used && resets_at

      elapsed = (100 - (resets_at - now) * 100.0 / WINDOW_SECONDS[label]).clamp(0, 100)
      [label, { "used" => now < resets_at ? used : 0, "elapsed" => elapsed }]
    end
  end
end

module OpenCodeGo
  URL = "https://opencode.ai/inference/go/v1/usage"
  CACHE = File.join(Dir.tmpdir, "statusline-go-usage.json")
  CURL_ARGS = ["-sS", "-f", "--max-time", "3", "-K", "-", URL].freeze
  TTL = 5

  def self.limits(_status)
    cached = fresh_cache
    return cached if cached

    fetched = fetch
    File.write(CACHE, JSON.generate(fetched)) if fetched.any? rescue nil
    fetched
  end

  def self.fresh_cache(ttl = TTL)
    return unless File.exist?(CACHE) && Time.now - File.mtime(CACHE) < ttl

    JSON.parse(File.read(CACHE))
  rescue JSON::ParserError
    nil
  end

  # 理由: トークンを curl の引数に出すと ps に見えるので、設定として標準入力で渡す
  def self.fetch
    token = ENV["ANTHROPIC_AUTH_TOKEN"].to_s
    return {} if token.empty? || token.match?(/["\\\s]/)

    out, _, status = Open3.capture3("curl", *CURL_ARGS, stdin_data: %(header = "Authorization: Bearer #{token}"\n))
    return {} unless status.success?

    body = JSON.parse(out)
    return {} unless body.is_a?(Hash)

    { "5h" => body.dig("usage", "rolling", "percent"), "7d" => body.dig("usage", "weekly", "percent") }.select { |_, percent| percent.is_a?(Numeric) }.transform_values(&:to_f)
  rescue SystemCallError, JSON::ParserError, TypeError
    {}
  end
end

def usage_source(env = ENV) = env["ANTHROPIC_BASE_URL"].to_s.include?("opencode.ai") ? OpenCodeGo : ClaudeSubscription

def main(argv)
  if argv.empty?
    cmd_line(JSON.parse(STDIN.read))
  elsif argv == ["-h"] || argv == ["--help"]
    puts USAGE
  elsif argv == ["reply-tokens"]
    cmd_reply_tokens(STDIN.read)
  elsif argv == ["context-notice"]
    cmd_context_notice(STDIN.read)
  elsif argv == ["tool-notice"]
    cmd_tool_notice(STDIN.read)
  elsif argv == ["pace"]
    puts JSON.generate("claude" => ClaudeSubscription.pace(Time.now.to_i), "cxgo" => OpenCodeGo.fresh_cache(3600) || {})
  elsif argv.first == "usage" && argv.size <= 2
    cmd_usage(argv[1] || ENV["HC_TERMINAL_ID"] || abort("statusline: $HC_TERMINAL_ID is not set (run inside a hc terminal)"))
  elsif argv.first == "context" && argv.size <= 2
    cmd_context(argv[1])
  else
    abort "statusline: usage: statusline.rb [reply-tokens | context-notice | tool-notice | pace | usage [<terminal>] | context [<transcript>]]"
  end
end

def cmd_line(status)
  transcript = status["transcript_path"]
  remember_transcript(status["session_id"], transcript)
  model = status.fetch("model", {}).fetch("display_name", "Claude")
  terminal = herdr_terminal
  label_agent(terminal, status.dig("model", "display_name"), status.dig("effort", "level"))
  ctx = status.dig(*CTX_PLACE, "used_percentage")
  fields = ctx ? { "ctx" => ctx } : {}
  fields.merge!(usage_source.limits(status))
  ClaudeSubscription.remember(status) if usage_source == ClaudeSubscription
  fields.merge!(system_percents)
  cols = terminal&.fetch("cols", nil)
  rows = LAYOUTS.map { render(it, model, fields) }.find { |laid_out| cols.nil? || laid_out.map { visible_width(it) }.max <= cols }
  print((rows || render(LAYOUTS.last, model, fields)).join("\n"))
end

def render(layout, model, fields)
  first = [model] + MAIN_LABELS.filter_map { |label| field(label, fields[label], layout[:main]) if fields.key?(label) }
  second = SYSTEM_LABELS.filter_map { |label| field(label, fields[label], layout[:system]) if fields.key?(label) }
  layout[:rows] == 1 ? [row(first + second)] : [row(first), row(second)].reject { it.empty? }
end

def row(parts) = parts.map { " #{it} " }.join("#{DIM}#{SEP}#{RESET}")

def visible_width(text) = text.gsub(/\e\[[0-9;]*m/, "").size

# herdr の中なら hc get の返り値（cols・labels など）。外や失敗のときは nil（LAYOUTS の先頭を使う）
def herdr_terminal
  id = ENV["HC_TERMINAL_ID"] or return
  JSON.parse(sample("hc", "get", id).to_s)
rescue JSON::ParserError
  nil
end

# herdr-mods の Agents のカードが読むラベル。今のラベルと違うときだけ、待たずに裏で付ける。
# effort が渡らないときは、前の値を消す（hc label は key= で消える）。モデルが渡らないときは触らない
def label_agent(terminal, model, effort)
  return unless terminal

  wanted = model ? { "agent.model" => model } : {}
  wanted["agent.effort"] = effort.to_s
  changes = wanted.filter_map { |key, value| "#{key}=#{value}" unless terminal.dig("labels", key).to_s == value }
  return if changes.empty?

  Process.detach(Process.spawn("hc", "label", ENV.fetch("HC_TERMINAL_ID"), *changes, in: File::NULL, out: File::NULL, err: File::NULL))
rescue SystemCallError
  nil
end

def cmd_usage(terminal)
  if usage_source == OpenCodeGo && OpenCodeGo.limits({}).empty?
    abort "statusline: could not read the OpenCode Go usage (is $ANTHROPIC_AUTH_TOKEN set and the API reachable?)"
  end
  screen, error, status = Open3.capture3("hc", "read", "--lines", "0", terminal)
  abort "statusline: hc read #{terminal} failed: #{error.strip}" unless status.success?
  percents = usage_on(screen.force_encoding("UTF-8").lines)
  abort "statusline: no status line with a 5h or 7d field on the screen" unless percents
  shown = percents.map { |label, percent| percent == UNREADABLE ? "#{label} ?" : "#{label} #{percent}%" }.join(" ")
  abort "statusline: the status line is cut off on the screen: #{shown}" if percents.value?(UNREADABLE)
  puts shown
end

def cmd_context(transcript)
  context = read_transcript(transcript || recorded_transcript).context
  puts "context #{context} #{over_limit?(context) ? "over" : "within"} #{CONTEXT_LIMIT}"
rescue TranscriptError => e
  abort "statusline: #{e.message}"
end

def cmd_reply_tokens(input)
  hook = JSON.parse(input)
  transcript = read_answered_transcript(hook["transcript_path"])
  message = "tokens: this reply #{usage_summary(transcript.reply)} · total #{usage_summary(transcript.totals)} · context #{compact_tokens(transcript.context)}"
  message += " ⚠ #{OVER_LIMIT_TEXT}。引き継ぐ" if over_limit?(transcript.context)
  puts JSON.generate("systemMessage" => message)
rescue TranscriptError, JSON::ParserError
  nil
end

def cmd_context_notice(input)
  context = read_transcript(JSON.parse(input)["transcript_path"]).context
  return unless over_limit?(context)

  notice = "#{OVER_LIMIT_TEXT}（今 #{compact_tokens(context)}）。引き継ぐ: #{HANDOVER}。"
  print_context("UserPromptSubmit", notice)
rescue TranscriptError, JSON::ParserError
  nil
end

def cmd_tool_notice(input)
  hook = JSON.parse(input)
  return if hook["agent_id"]

  ids = Array(hook["tool_calls"]).filter_map { it["tool_use_id"] }
  called = ->(reply) { reply.tool_ids.intersect?(ids) }
  replies = read_transcript_until(hook["transcript_path"], TOOL_WAIT_SECONDS) { it.tool_replies.any?(&called) }.tool_replies
  index = replies.rindex(&called) or return
  notice = growth_notice(index.zero? ? nil : replies[index - 1].context, replies[index].context)
  print_context("PostToolBatch", notice) if notice
rescue TranscriptError, JSON::ParserError
  nil
end

def growth_notice(previous, context)
  mark = CONTEXT_MARKS.find { context > it && previous.to_i <= it }
  grown = previous && context - previous >= CONTEXT_JUMP ? "前の道具の時から #{compact_tokens(context - previous)} 増えた" : nil
  return grown && "会話が#{grown}（今 #{compact_tokens(context)}）。" unless mark

  advice = mark == CONTEXT_LIMIT ? "区切りを付けて引き継ぐ量になっている（引き継ぎ方: #{HANDOVER}）。" : "大きい物は丸ごと読まずサブエージェントに任せると、会話に入る量が少なくて済む。"
  "会話が#{mark / 10_000}万トークンを超えた（#{["今 #{compact_tokens(context)}", grown].compact.join("、")}）。#{advice}"
end

def print_context(event, text) = puts(JSON.generate("hookSpecificOutput" => { "hookEventName" => event, "additionalContext" => text }))

def read_answered_transcript(path) = read_transcript_until(path, REPLY_WAIT_SECONDS, &:answered)

def read_transcript_until(path, seconds)
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
  loop do
    late = Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
    begin
      transcript = read_transcript(path)
      return transcript if yield(transcript) || late
    rescue TranscriptError
      raise if late || !File.file?(path.to_s)
    end
    sleep 0.05
  end
end

def message_content(entry) = entry["message"].is_a?(Hash) ? entry["message"]["content"] : nil

def answer_text?(entry)
  content = message_content(entry)
  entry["type"] == "assistant" && content.is_a?(Array) && content.any? { it.is_a?(Hash) && it["type"] == "text" }
end

def tool_use_ids(message)
  content = message["content"]
  content.is_a?(Array) ? content.filter_map { it["id"] if it.is_a?(Hash) && it["type"] == "tool_use" } : []
end

def usage_summary(usage) = "#{compact_tokens(token_total(usage))} (#{cache_percent(usage)}% cached)"

def queued_prompt?(entry)
  queued = entry["attachment"]
  queued.is_a?(Hash) && queued["type"] == "queued_command" && queued["origin"].is_a?(Hash) && queued["origin"]["kind"] == "human"
end

def typed_prompt?(entry)
  return queued_prompt?(entry) if entry["type"] == "attachment"
  return false unless entry["type"] == "user"
  return false if entry["isMeta"] || entry["isSidechain"] || entry["isCompactSummary"]
  return false unless [nil, "human"].include?(entry["origin"].is_a?(Hash) ? entry["origin"]["kind"] : nil)

  content = message_content(entry)
  content.is_a?(String) || (content.is_a?(Array) && content.none? { it.is_a?(Hash) && it["type"] == "tool_result" })
end

def over_limit?(context) = context > CONTEXT_LIMIT

def transcript_file(session_id) = File.join(Dir.tmpdir, "statusline-transcript-#{session_id}")

def remember_transcript(session_id, transcript)
  return unless session_id.is_a?(String) && transcript.is_a?(String)
  return if session_id.empty? || transcript.empty?

  File.write(transcript_file(session_id), transcript)
rescue SystemCallError, ArgumentError
  nil
end

def recorded_transcript
  session_id = ENV["CLAUDE_CODE_SESSION_ID"].to_s
  raise TranscriptError, "CLAUDE_CODE_SESSION_ID is not set (pass <transcript>)" if session_id.empty?

  file = transcript_file(session_id)
  raise TranscriptError, "no recorded transcript for this session: #{file}" unless File.file?(file)

  transcript = File.read(file, encoding: "UTF-8").strip
  raise TranscriptError, "no transcript path recorded for this session: #{file}" if transcript.empty?

  transcript
rescue SystemCallError, ArgumentError => e
  raise TranscriptError, "cannot read recorded transcript: #{file} (#{e.message})"
end

def read_transcript(path)
  raise TranscriptError, "no transcript file: #{path}" unless path.is_a?(String) && !path.empty? && File.file?(path)

  usage = Hash.new(0)
  reply = Hash.new(0)
  seen = {}
  count = 0
  context = 0
  answered = false
  tool_replies = {}
  File.foreach(path, encoding: "UTF-8") do |line|
    next if line.strip.empty?

    entry = JSON.parse(line)
    next unless entry.is_a?(Hash)

    reply.clear if typed_prompt?(entry)
    if entry["subtype"] == "compact_boundary"
      context = 0
      tool_replies.clear
    end
    answered = answer_text?(entry) if %w[user assistant].include?(entry["type"]) && !entry["isSidechain"]
    next unless entry["type"] == "assistant"

    message = entry["message"]
    next unless message.is_a?(Hash)

    fields = message["usage"]
    next unless fields.is_a?(Hash)

    present = TOKEN_FIELDS.select { fields[it].is_a?(Numeric) }
    next if present.empty?

    input = CACHE_INPUT_FIELDS.sum { fields[it].is_a?(Numeric) ? fields[it].to_i : 0 }
    context = input if input.positive?

    id = message["id"]
    tools = entry["isSidechain"] ? [] : tool_use_ids(message)
    (tool_replies[id] ||= ToolReply.new(input, [])).tool_ids.concat(tools) if input.positive? && tools.any?
    next if id && seen[id]

    seen[id] = true if id
    present.each do |field|
      usage[field] += fields[field].to_i
      reply[field] += fields[field].to_i
    end
    count += 1
  end
  raise TranscriptError, "no usage in transcript: #{path}" if count.zero?

  Transcript.new(usage, context, reply, answered, tool_replies.values)
rescue JSON::ParserError, ArgumentError, SystemCallError, RangeError => e
  raise TranscriptError, "cannot read transcript #{path}: #{e.message}"
end

def token_total(usage) = TOKEN_FIELDS.sum { usage[it] }

def cache_percent(usage)
  input = CACHE_INPUT_FIELDS.sum { usage[it] }
  input.zero? ? 0 : (usage[CACHE_READ] * 200 + input) / (2 * input)
end

def compact_tokens(count)
  return count.to_s if count < 1_000

  unit, suffix = count >= 1_000_000 ? [1_000_000, "M"] : [1_000, "k"]
  tenths = (count * 10 + unit / 2) / unit
  "#{tenths / 10}.#{tenths % 10}#{suffix}"
end

# cpu / mem / disk は数秒ごとにだけ取り直し、間は一時フォルダのキャッシュを使う。取れなかった欄は出さない
def system_percents
  cached = read_cache
  return cached if cached

  fresh = { "cpu" => sample_cpu, "mem" => sample_mem, "disk" => sample_disk }.compact
  File.write(SYSTEM_CACHE, JSON.generate(fresh)) rescue nil
  fresh
end

def read_cache
  return unless File.exist?(SYSTEM_CACHE) && Time.now - File.mtime(SYSTEM_CACHE) < SYSTEM_TTL

  JSON.parse(File.read(SYSTEM_CACHE))
rescue JSON::ParserError
  nil
end

def sample(*command)
  out, _, status = Open3.capture3(*command)
  status.success? ? out : nil
rescue SystemCallError
  nil
end

def sample_cpu
  total = sample("ps", "-A", "-o", "%cpu")&.lines&.drop(1)&.sum { it.to_f }
  cores = sample("sysctl", "-n", "hw.ncpu").to_i
  (total / cores).clamp(0, 100) if total && cores.positive?
end

# Activity Monitor の「使用済みメモリ」: App メモリ（anonymous - purgeable）+ 確保済み + 圧縮
def sample_mem
  vm = sample("vm_stat")
  total = sample("sysctl", "-n", "hw.memsize").to_i
  return unless vm && total.positive?

  page = vm[/page size of (\d+) bytes/, 1].to_i
  pages = ->(name) { vm[/^#{name}:\s+(\d+)/, 1].to_i }
  used = pages["Anonymous pages"] - pages["Pages purgeable"] + pages["Pages wired down"] + pages["Pages occupied by compressor"]
  (used * page * 100.0 / total).clamp(0, 100)
end

def sample_disk = sample("df", "-k", DISK)&.lines&.last.to_s[/(\d+)%/, 1]&.to_f

def field(label, percent, bar_width)
  shown = [bar_width && bar(percent, bar_width), "#{percent.round(half: :even)}%"].compact.join(" ")
  "#{label} #{color(percent)}#{shown}#{RESET}"
end

def color(percent)
  if percent < 50
    "\e[38;2;#{(percent * 5.1).to_i};200;80m"
  else
    "\e[38;2;255;#{[(200 - (percent - 50) * 4).to_i, 0].max};60m"
  end
end

def bar(percent, width)
  filled = percent.clamp(0, 100) * width / 100.0
  full = filled.to_i
  return "█" * width if full == width

  part = ((filled - full) * 8).to_i
  "█" * full + (part.zero? ? EMPTY : BLOCKS[part]) + EMPTY * (width - full - 1)
end

def usage_on(lines)
  lines.reverse_each do |line|
    found = USAGE_LABELS.to_h { [it, percent_on(line, it)] }
    return found.to_h { |label, percent| [label, percent || missing_percent(line, label)] } if found.values.any?
  end
  nil
end

def percent_on(line, label)
  line[/#{field_start(label)}(?:[#{BAR_CHARS}]+ )?(\d+)%/, 1] || (UNREADABLE if line.match?(/#{field_start(label).rstrip}[ #{BAR_CHARS}]*\d*…?\s*$/))
end

def missing_percent(line, label)
  cut_before_field = line.rstrip.end_with?("…") && SHOWN_AFTER.fetch(label).none? { line.include?(field_start(it)) }
  cut_before_field ? UNREADABLE : "0"
end

def field_start(label) = "#{SEP} #{label} "

main(ARGV)
