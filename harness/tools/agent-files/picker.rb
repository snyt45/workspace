require "io/console/size"
require "open3"
require "time"
require_relative "../lib/fzf_list"
require_relative "failed"
require_relative "file_kind"

module AgentFiles
  class Picker
    include FzfList

    HEAD_LINES = 60
    # 理由: herdr-app にプレビューを出す手順は nvim の preview.lua が持つ（ペインの見出しの Preview と同じ）。画面の無い nvim で呼んですぐ終えると、
    # この端末が裏に回り、プレビューの q（preview-back）でこのシェルが戻る
    TOGGLE_PREVIEW = "lua require('features.preview').toggle()"
    KIND_COLORS = { "md" => :cyan, "markdown" => :cyan, "mdx" => :cyan, "html" => :yellow, "pdf" => :magenta }
    FileKind::IMAGES.each { KIND_COLORS[it.delete_prefix(".")] = :green }
    NARROW_COLUMNS = 100
    SHELL_PATTERN = ->(kinds) { kinds.map { "*#{it}" }.join("|") }
    PREVIEW = <<~'SH'.tr("\n", " ").gsub("HEAD", HEAD_LINES.to_s).sub("HTML_KINDS", SHELL_PATTERN.(FileKind::HTML)).sub("IMAGE_OR_PDF_KINDS", SHELL_PATTERN.(FileKind::IMAGES + %w[.pdf]))
      f={3}; [ -f "$f" ] || f={2};
      case "$f" in
        HTML_KINDS) perl -0pe 's/<(style|script)\b.*?<\/\1>//gis; s/<[^>]+>//g; s/\n\s*\n+/\n/g; s/^\s+//' "$f" | head -n HEAD;;
        IMAGE_OR_PDF_KINDS) echo "(image / pdf: Enter to open)";;
        *) head -n HEAD "$f";;
      esac
    SH

    def initialize(entries)
      @entries = entries.reverse
    end

    def call
      raise Failed, "nothing yet (agents add files with agent-files add)" if @entries.empty?
      open_file(choose)
    end

    private

    def choose
      header, lines = menu_lines
      line, status = Open3.capture2("fzf", *fzf_options(header), stdin_data: lines.join("\n"))
      raise Cancelled unless status.success?
      path = line.chomp.split("\t")[1]
      raise Failed, "the file is gone: #{path}" unless File.file?(path)
      path
    end

    def fzf_options(header)
      hidden = IO.console_size.last < NARROW_COLUMNS ? ",hidden" : ""
      FzfList.options(label: "agent-files", header:, footer: "Enter open   Ctrl+/ preview   Esc cancel", preview: PREVIEW, window: "right,50%,rounded#{hidden}", preview_label_field: 4)
    end

    # 例: "3m  wren  md    読む場所の2段目\t<写し>\t<元>\t<題>"（見える物\t開く物\t中身の元\t見出し）。題を最後に置くので長くても列がずれない
    def menu_lines
      rows = @entries.map { [age_of(it.time), it.from, kind_of(it), it.title] }
      widths = [rows.map { display_width(it[0]) }.max, [rows.map { display_width(it[1]) }.max, 8].min, [rows.map { display_width(it[2]) }.max, 4].max]
      lines = @entries.zip(rows).map do |entry, (age, from, kind, title)|
        cells = [paint(pad(age, widths[0], right: true), :dim), paint(pad(clip(from, widths[1]), widths[1]), :bold), paint(pad(kind, widths[2]), KIND_COLORS.fetch(kind, :dim)), title, paint(File.file?(entry.path) ? "" : "（消えた）", :red)]
        "#{cells.reject(&:empty?).join("  ")}\t#{entry.path}\t#{entry.source}\t#{entry.title}"
      end
      labels = [pad("when", widths[0], right: true), pad("from", widths[1]), pad("kind", widths[2]), "title"]
      [paint(labels.join("  "), :dim), lines]
    end

    # 元のファイルの拡張子（Markdown は HTML に描いた写しでなく、元の md）。無ければ "-"
    def kind_of(entry)
      File.extname(entry.source).delete_prefix(".").downcase.then { it.empty? ? "-" : it }
    end

    def age_of(time)
      seconds = Time.now - Time.strptime(time, "%Y-%m-%d %H:%M")
      seconds < 7 * 86_400 ? ago(seconds) : time[5..9].tr("-", "/")
    end

    def open_file(path)
      kind = File.extname(path).downcase
      in_herdr = !ENV["HC_TERMINAL_ID"].to_s.empty?
      if FileKind::OPENED_BY_MACOS.include?(kind) || (!in_herdr && FileKind::IMAGES.include?(kind))
        exec("open", path)
      elsif in_herdr && (FileKind::MARKDOWN + FileKind::IMAGES).include?(kind)
        exec("nvim", "--headless", "-R", "-c", TOGGLE_PREVIEW, "-c", "qa!", path)
      else
        exec("nvim", "-R", path)
      end
    end
  end
end
