require "io/console/size"
require "open3"
require "time"
require_relative "../lib/fzf_list"
require_relative "failed"
require_relative "file_kind"
require_relative "history"
require_relative "page_view"

module AgentFiles
  class Picker
    include FzfList

    HEAD_LINES = 60
    # 理由: herdr-app にプレビューを出す手順は herdr-mods の nvim プラグインが持つ（ペインの見出しの Preview と同じ）。画面の無い nvim で呼んですぐ終えると、
    # この端末が裏に回り、プレビューの q（preview-back）でこのシェルが戻る
    SHOW_PREVIEW = "HerdrPreview"
    KIND_COLORS = { "md" => :cyan, "markdown" => :cyan, "html" => :yellow, "pdf" => :magenta, "report" => :magenta }
    FileKind::IMAGES.each { KIND_COLORS[it.delete_prefix(".")] = :green }
    NARROW_COLUMNS = 100
    SHELL_PATTERN = ->(kinds) { kinds.map { "*#{it}" }.join("|") }
    PREVIEW = <<~'SH'.tr("\n", " ").gsub("HEAD", HEAD_LINES.to_s).sub("HTML_KINDS", SHELL_PATTERN.(FileKind::HTML)).sub("IMAGE_OR_PDF_KINDS", SHELL_PATTERN.(FileKind::IMAGES + %w[.pdf]))
      f={3}; [ -f "$f" ] || f={2};
      case "$f" in
        HTML_KINDS) perl -CSD -0pe 's/<(style|script)\b.*?<\/\1>//gis; s/<[^>]+>//g; s/&(?:(lt|gt|amp|quot)|#x([0-9a-fA-F]+)|#(\d+));/$1 ? {lt=>q(<),gt=>q(>),amp=>q(&),quot=>q(")}->{$1} : chr($2 ? hex($2) : $3)/ge; s/\n\s*\n+/\n/g; s/^\s+//' "$f" | head -n HEAD;;
        IMAGE_OR_PDF_KINDS) echo "(image / pdf: Enter to open)";;
        *) head -n HEAD "$f";;
      esac
    SH

    BROWSER_KEY = "ctrl-o"

    def initialize(entries, page: PageView.new)
      @page = page
      @entries = entries.sort_by.with_index { |entry, index| [entry.time, index] }.reverse
    end

    def call
      raise Failed, "nothing yet (agents add files with agent-files add)" if @entries.empty?
      path, in_browser = choose
      open_file(path, in_browser:)
    end

    private

    def choose
      header, lines = menu_lines
      output, status = Open3.capture2("fzf", *fzf_options(header), stdin_data: lines.join("\n"))
      raise Cancelled unless status.success?
      printed = output.lines(chomp: true)
      path = printed.find { it.include?("\t") }.split("\t")[1]
      raise Failed, "the file is gone: #{path}" unless File.file?(path)
      [path, printed.include?(BROWSER_KEY)]
    end

    def fzf_options(header)
      hidden = IO.console_size.last < NARROW_COLUMNS ? ",hidden" : ""
      options = FzfList.options(label: "agent-files", header:, footer: "#{keys_help}  Ctrl+/ preview  Esc cancel", preview: PREVIEW, window: "right,50%,rounded#{hidden}", preview_label_field: 4)
      [*options, "--bind=#{BROWSER_KEY}:print(#{BROWSER_KEY})+accept"]
    end

    def keys_help = @page.available? ? "Enter terminal  Ctrl+O browser" : "Enter / Ctrl+O browser"

    # 例: "3m  wren  md    読む場所の2段目\t<写し>\t<元>\t<題>"（見える物\t開く物\t中身の元\t見出し）。題を最後に置くので長くても列がずれない
    def menu_lines
      rows = @entries.map { [age_of(it.time), it.from, it.kind, it.title] }
      widths = [rows.map { display_width(it[0]) }.max, [rows.map { display_width(it[1]) }.max, 10].min, [rows.map { display_width(it[2]) }.max, 4].max]
      lines = @entries.zip(rows).map do |entry, (age, from, kind, title)|
        cells = [paint(pad(age, widths[0], right: true), :dim), paint(pad(clip(from, widths[1]), widths[1]), :bold), paint(pad(kind, widths[2]), KIND_COLORS.fetch(kind, :dim)), title, paint(File.file?(entry.path) ? "" : "（消えた）", :red)]
        "#{cells.reject(&:empty?).join("  ")}\t#{entry.path}\t#{entry.source}\t#{entry.title}"
      end
      labels = [pad("when", widths[0], right: true), pad("from", widths[1]), pad("kind", widths[2]), "title"]
      [paint(labels.join("  "), :dim), lines]
    end

    def age_of(time)
      seconds = Time.now - Time.parse(time)
      seconds < 7 * 86_400 ? ago(seconds) : time[5..9].tr("-", "/")
    end

    def open_file(path, in_browser:)
      kind = File.extname(path).downcase
      in_herdr = !ENV["HC_TERMINAL_ID"].to_s.empty?
      if FileKind.html?(path) && !in_browser && @page.available?
        open_page(path)
      elsif FileKind::OPENED_BY_MACOS.include?(kind) || (!in_herdr && FileKind::IMAGES.include?(kind))
        exec("open", path)
      elsif in_herdr && FileKind::IMAGES.include?(kind)
        exec("nvim", "--headless", "-R", "-c", SHOW_PREVIEW, "-c", "qa!", path)
      else
        exec("nvim", "-R", path)
      end
    end

    def open_page(path)
      @page.show(path)
    rescue TerminalBrowser::CompanionFailed => e
      raise Failed, e.message
    rescue TerminalBrowser::Failed, SystemCallError => e
      warn "agent-files: #{e.message.lines.first.to_s.strip}。ブラウザで開きます"
      exec("open", path)
    end
  end
end
