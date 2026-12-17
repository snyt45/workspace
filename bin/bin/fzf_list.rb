module FzfList
  module_function

  COLORS = { dim: 2, bold: 1, red: 31, green: 32, yellow: 33, cyan: 36, magenta: 35 }
  WIDE = /[\p{Han}\p{Hiragana}\p{Katakana}　-〿＀-｠￠-￦가-힣]/
  COLOR_SPEC = "fg+:-1:bold,bg+:-1,hl:3,hl+:3:bold,pointer:5,prompt:5,border:-1:dim,label:5,header:-1:dim,footer:-1:dim,info:-1:dim,preview-border:-1:dim,preview-label:5"

  def options(label:, header:, footer:, preview:, window:, preview_label_field:)
    label_command = "transform-preview-label(printf ' %s ' {#{preview_label_field}})"
    ["--ansi", "--border=rounded", "--border-label= #{label} ", "--padding=0,1", "--height=80%", "--reverse", "--info=hidden", "--no-separator",
     "--prompt=/ ", "--pointer=>", "--gutter= ", "--no-scrollbar", "--delimiter=\t", "--with-nth=1", "--header-first", "--color=#{COLOR_SPEC}",
     "--header=#{header}", "--footer=#{paint(footer, :dim)}", "--preview=#{preview}", "--preview-window=#{window}",
     "--bind=ctrl-/:toggle-preview,start:#{label_command},focus:#{label_command}"]
  end

  def paint(text, color) = text.empty? ? text : "\e[#{COLORS.fetch(color)}m#{text}\e[0m"
  def display_width(text) = text.each_char.sum { it.match?(WIDE) ? 2 : 1 }

  def pad(text, width, right: false)
    gap = " " * [width - display_width(text), 0].max
    right ? gap + text : text + gap
  end

  def clip(text, width)
    return text if display_width(text) <= width
    kept = +""
    text.each_char { |char| break if display_width(kept + char) >= width; kept << char }
    kept + "…"
  end

  def ago(seconds)
    if seconds < 90 then "#{seconds.to_i}s"
    elsif seconds < 5400 then "#{(seconds / 60).round}m"
    elsif seconds < 129_600 then "#{(seconds / 3600).round}h"
    else "#{(seconds / 86_400).round}d"
    end
  end
end
