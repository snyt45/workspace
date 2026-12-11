#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "open3"

USAGE = <<~TEXT
  statusline - the status line of Claude Code: model │ ctx │ 5h │ 7d, each field "name bar N%"
  usage: statusline.rb                      print the line from the JSON Claude Code passes on stdin
         statusline.rb usage [<terminal>]   print "5h 47% 7d 56%" read from the status line on the hc screen
                                            (default $HC_TERMINAL_ID; a missing 5h or 7d field reads as 0%)
TEXT

BLOCKS = " ▏▎▍▌▋▊▉█".freeze
EMPTY = "░".freeze
SEP = "│".freeze
RESET = "\e[0m".freeze
DIM = "\e[2m".freeze
FIELDS = { "ctx" => %w[context_window], "5h" => %w[rate_limits five_hour], "7d" => %w[rate_limits seven_day] }.freeze
USAGE_LABELS = %w[5h 7d].freeze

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
  parts = [status.fetch("model", {}).fetch("display_name", "Claude")]
  FIELDS.each do |label, place|
    percent = status.dig(*place, "used_percentage")
    parts << field(label, percent) unless percent.nil?
  end
  print parts.map { |part| " #{part} " }.join("#{DIM}#{SEP}#{RESET}")
end

def cmd_usage(terminal)
  screen, error, status = Open3.capture3("hc", "read", "--lines", "0", terminal)
  abort "statusline: hc read #{terminal} failed: #{error.strip}" unless status.success?
  percents = usage_on(screen.force_encoding("UTF-8").lines)
  abort "statusline: no status line with a 5h or 7d field on the screen" unless percents
  puts percents.map { |label, percent| "#{label} #{percent}%" }.join(" ")
end

def field(label, percent)
  "#{label} #{color(percent)}#{bar(percent)} #{percent.round(half: :even)}%#{RESET}"
end

def color(percent)
  if percent < 50
    "\e[38;2;#{(percent * 5.1).to_i};200;80m"
  else
    "\e[38;2;255;#{[(200 - (percent - 50) * 4).to_i, 0].max};60m"
  end
end

def bar(percent, width = 10)
  filled = percent.clamp(0, 100) * width / 100.0
  full = filled.to_i
  return "█" * width if full == width

  "█" * full + BLOCKS[((filled - full) * 8).to_i] + EMPTY * (width - full - 1)
end

def usage_on(lines)
  lines.reverse_each do |line|
    found = USAGE_LABELS.map { |label| [label, line[usage_pattern(label), 1]] }.to_h
    return found.transform_values { |percent| percent || "0" } if found.values.any?
  end
  nil
end

def usage_pattern(label)
  /#{SEP} #{Regexp.escape(label)} [#{Regexp.escape(BLOCKS + EMPTY)}]+ (\d+)%/
end

main(ARGV)
