require "tmpdir"

class StartingState < SpecMdWorld
  AGENT_FILES = File.join(DOTFILES, "harness/tools/agent-files/agent-files")
  HOOK = File.join(DOTFILES, "harness/tools/agent-files/hook")
  FAKE_NETWORK = File.join(DOTFILES, "harness/tools/agent-files/fake_network.mjs")
  FIRST_SECOND = "Time.new(2026, 12, 18, 12, 0, 0)"
  WORK_FILES = {
    "plan-a.txt" => "# 案A\n", "plan-b.txt" => "# 案B\n", "shot.png" => "png",
    "run.log" => "log\n", "paper.pdf" => "%PDF", "note.md" => "# 本文\n",
    "page.html" => "<style>p{}</style><h1>見出し</h1>\n<p>本文</p>\n",
  }

  CLOCK_THAT_ADVANCES_A_SECOND_PER_ADD = <<~RUBY
    count_file = File.join(__dir__, "clock")
    count = File.exist?(count_file) ? File.read(count_file).to_i : 0
    File.write(count_file, count + 1) if %w[add ensure].include?(ARGV.first)
    NOW = #{FIRST_SECOND} + count
    class Time
      class << self
        def now(**) = NOW
      end
    end
  RUBY

  FAKE_FZF = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    option = ->(name) { ARGV.find { it.start_with?("--#{name}=") }.split("=", 2).last }
    plain = ->(text) { text.gsub(/\e\[[\d;]*m/, "") }
    typed, menu = File.read(File.join(__dir__, "typed")), STDIN.read.lines(chomp: true)
    rows = menu.map { plain.(it).split("\t") }
    chosen = typed == "(Esc)" ? nil : rows.find { it.first.include?(typed) }
    cursor = chosen || rows.first
    preview_command = option["preview"].sub("{3}", "'#{cursor[2]}'").sub("{2}", "'#{cursor[1]}'")
    label_command = option["bind"][/transform-preview-label\((printf[^)]*)\)/, 1].sub("{4}", cursor[3].inspect)
    warn plain.(option["header"]), option["prompt"] + typed
    rows.each { warn "#{it.equal?(cursor) ? '>' : ' '} #{it.first}" }
    unless option["preview-window"].end_with?("hidden")
      warn "──#{IO.popen(['sh', '-c', label_command], &:read)}──"
      preview = IO.popen(["sh", "-c", preview_command], &:read)
      warn preview unless preview.empty?
    end
    warn plain.(option["footer"])
    exit 130 unless chosen
    print menu[rows.index(chosen)] + "\n"
  RUBY

  FAKE_HC = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    names = { "T-own" => { "name" => "wren" }, "T-unnamed" => {} }
    labels = names[ARGV[1]]
    exit 1 unless ARGV.first == "get" && labels
    puts({ "labels" => labels }.to_json)
  RUBY

  FAKE_OPENER = ->(name) { "#!#{RbConfig.ruby}\n" + %(warn "#{name} \#{ARGV.join(' ')}"\n) }

  def initialize(state)
    super()
    state = Array(state)
    @aliases = [["/home", root], ["/tmp/work", Dir.mktmpdir("agent-files-", "/tmp").then { File.realpath(it) }]]
    folder("work")
    WORK_FILES.each { |name, text| write("work/#{name}", text) }
    write("bin/clock.rb", CLOCK_THAT_ADVANCES_A_SECOND_PER_ADD)
    write("bin/agent-files", "#!/bin/sh\nexec #{RbConfig.ruby} -r#{path('bin/clock.rb')} #{AGENT_FILES} \"$@\"\n", executable: true)
    write("bin/fzf", FAKE_FZF, executable: true)
    write("bin/nvim", FAKE_OPENER.("nvim"), executable: true)
    write("bin/open", FAKE_OPENER.("open"), executable: true)
    write("bin/hc", FAKE_HC.sub("puts(", "require 'json'; puts("), executable: true)
    write("bin/agent-files-hook", File.read(HOOK), executable: true)
    write("requests", "")
    write("state/reads.tsv", state.filter_map { history_line(it) }.join)
  end

  def cleanup
    FileUtils.rm_rf(@aliases.last.last)
    super
  end

  def before_command(expected_screen)
    write("bin/typed", expected_screen.filter_map { it[%r{\A/ (.+)}, 1] }.first.to_s)
  end

  def command_folder = path("work")
  def command_env
    { "XDG_STATE_HOME" => path("state"), "HC_TERMINAL_ID" => nil, "COLUMNS" => "120",
      "NODE_OPTIONS" => "--import=file://#{FAKE_NETWORK}", "FAKE_NETWORK_LOG" => path("requests") }
  end
  def steady(line) = to_shown(line)
  def run(command, **) = super(command.map { to_real(it) }, **)

  private

  def to_real(text) = @aliases.reduce(text) { |shown, (name, real)| shown.gsub(name, real) }
  def to_shown(text) = @aliases.reverse.reduce(text) { |real, (name, folder)| real.gsub(folder, name) }

  def history_line(line)
    kind, time, from, title, file = line.split(/\s{2,}/)
    return unless %w[履歴 旧履歴].include?(kind)
    [time, from, title, *([path(file)] * (kind == "履歴" ? 2 : 1))].join("\t") + "\n"
  end
end
