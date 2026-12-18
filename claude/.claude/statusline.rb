#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "open3"
require "tmpdir"

USAGE = <<~TEXT
  statusline - the status line of Claude Code: model │ ctx │ 5h │ 7d, each field "name bar N%"; the layout (rows, bar width) shrinks to fit the hc terminal width (see LAYOUTS)
  usage: statusline.rb                      print the line from the JSON Claude Code passes on stdin
         statusline.rb usage [<terminal>]   print "5h 47% 7d 56%" read from the status line on the hc screen
                                            (default $HC_TERMINAL_ID; a 5h or 7d field Claude Code did not show reads as 0%;
                                            one cut off at the edge of the screen is an error: exit 1, "7d ?" on stderr)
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
FIELDS = { "ctx" => %w[context_window], "5h" => %w[rate_limits five_hour], "7d" => %w[rate_limits seven_day] }
USAGE_LABELS = %w[5h 7d]
SHOWN_AFTER = { "5h" => %w[7d cpu mem disk], "7d" => %w[cpu mem disk] }
UNREADABLE = "?"
DISK = "/System/Volumes/Data"
SYSTEM_CACHE = File.join(Dir.tmpdir, "statusline-system.json")
SYSTEM_TTL = 5

def main(argv)
  if argv.empty?
    cmd_line(JSON.parse(STDIN.read))
  elsif argv == ["-h"] || argv == ["--help"]
    puts USAGE
  elsif argv.first == "usage" && argv.size <= 2
    cmd_usage(argv[1] || ENV["HC_TERMINAL_ID"] || abort("statusline: $HC_TERMINAL_ID is not set (run inside a hc terminal)"))
  else
    abort "statusline: usage: statusline.rb [usage [<terminal>]]"
  end
end

def cmd_line(status)
  model = status.fetch("model", {}).fetch("display_name", "Claude")
  terminal = herdr_terminal
  label_agent(terminal, status.dig("model", "display_name"), status.dig("effort", "level"))
  main = FIELDS.filter_map { |label, place| (percent = status.dig(*place, "used_percentage")) && [label, percent] }
  system = system_percents.to_a
  cols = terminal&.fetch("cols", nil)
  rows = LAYOUTS.map { render(it, model, main, system) }.find { |laid_out| cols.nil? || laid_out.map { visible_width(it) }.max <= cols }
  print((rows || render(LAYOUTS.last, model, main, system)).join("\n"))
end

def render(layout, model, main, system)
  first = [model] + main.map { |label, percent| field(label, percent, layout[:main]) }
  second = system.map { |label, percent| field(label, percent, layout[:system]) }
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
  screen, error, status = Open3.capture3("hc", "read", "--lines", "0", terminal)
  abort "statusline: hc read #{terminal} failed: #{error.strip}" unless status.success?
  percents = usage_on(screen.force_encoding("UTF-8").lines)
  abort "statusline: no status line with a 5h or 7d field on the screen" unless percents
  shown = percents.map { |label, percent| percent == UNREADABLE ? "#{label} ?" : "#{label} #{percent}%" }.join(" ")
  abort "statusline: the status line is cut off on the screen: #{shown}" if percents.value?(UNREADABLE)
  puts shown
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
