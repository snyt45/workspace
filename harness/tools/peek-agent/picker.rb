require "open3"
require_relative "../lib/fzf_list"

module PeekAgent
  Cancelled = Class.new(StandardError)

  class Picker
    include FzfList

    PREVIEW_LINES = 40
    SCREEN_END = <<~'AWK'
      /^\[hc\]/ { next }
      { line[NR] = $0 }
      END {
        last = NR
        for (i = NR; i > 1; i--) if (line[i] ~ /^[ \t]*(❯|>)/ && line[i - 1] ~ /^(─|━|-)+$/) { last = i - 2; break }
        while (last > 0 && line[last] ~ /^[ \t]*$|^(─|━|-)+$/) last--
        for (i = 1; i <= last; i++) print line[i]
      }
    AWK
    PREVIEW = "hc read --lines #{PREVIEW_LINES} {2} | awk '#{SCREEN_END}' | tail -n $FZF_PREVIEW_LINES"
    STATE_COLORS = { "working" => :green, "done" => :yellow }

    def initialize(terminals)
      @terminals = terminals
    end

    def call
      line = choose
      @terminals.find { it.address == line.chomp.split("\t")[1] }
    end

    private

    def choose
      header, lines = menu_lines
      options = FzfList.options(label: "peek-agent", header:, footer: "Enter attach   Ctrl+/ screen   Esc cancel", preview: PREVIEW, window: "down,45%,rounded", preview_label_field: 3)
      line, status = Open3.capture2("fzf", *options, stdin_data: lines.join("\n"))
      raise Cancelled unless status.success?
      line
    end

    # 例: fzf へ渡す行は "working  3m  wren  lead  .dotfiles  形の検査器の試作\tt1pt\twren · .dotfiles"（見える物\t番号\tプレビューの見出し）
    def menu_lines
      rows = @terminals.map do |terminal|
        indent = terminal.role == "worker" ? "  " : ""
        [terminal.status || "-", since_text(terminal), indent + (terminal.name || "-"), terminal.role, terminal.space, terminal.what]
      end
      widths = (0..4).map { |i| rows.map { |row| display_width(row[i]) }.max }
      widths[4] = [widths[4], 14].min
      lines = @terminals.zip(rows).map do |terminal, (state, since, name, role, space, what)|
        cells = [paint(pad(state, widths[0]), STATE_COLORS.fetch(state, :dim)), paint(pad(since, widths[1], right: true), :dim), paint(pad(name, widths[2]), :bold),
                 paint(pad(role, widths[3]), role == "lead" ? :magenta : :dim), paint(pad(clip(space, widths[4]), widths[4]), :cyan), what]
        "#{cells.join("  ")}\t#{terminal.address}\t#{terminal.name || "-"} · #{terminal.space}"
      end
      labels = %w[state since name role space what].each_with_index.map { |label, i| i < 5 ? pad(label, widths[i], right: i == 1) : label }
      [paint(labels.join("  "), :dim), lines]
    end

    def since_text(terminal) = terminal.status_ms ? ago(Time.now.to_f - terminal.status_ms / 1000.0) : ""
  end
end
