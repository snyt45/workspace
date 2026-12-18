class StartingState < SpecMdWorld
  PEEK_AGENT = File.join(DOTFILES, "harness/tools/peek-agent/peek-agent")
  PREVIEW_ROWS = 3
  TERMINAL_KEYS = { "場所" => "where", "札" => "label_name", "名前" => "name", "状態" => "status", "題" => "title", "終了" => "exited" }

  FAKE_HC = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    require "json"

    state = JSON.parse(File.read(File.join(__dir__, "hc.json")))
    exit 1 if state["broken"]
    terminals = state["terminals"]
    args = ARGV.dup
    command = args.shift
    find = ->(target) { terminals.find { |terminal| [terminal["address"], terminal["name"]].include?(target) } or exit(1) }

    case command
    when "ls"
      puts({ "terminals" => terminals.map { it.slice("address", "agent", "state", "where", "name", "status") } }.to_json)
    when "get"
      terminal = find.(args.first)
      status = { "state" => terminal["status"], "msg" => terminal["msg"] }.compact
      puts({ "labels" => terminal["labels"], "title" => terminal["title"], "status_ms" => terminal["status_ms"], "status" => status }.compact.to_json)
    when "read"
      puts state["screens"].fetch(find.(args.last)["address"], [])
    when "attach", "label"
      warn "hc #{command} #{args.join(' ')}"
    end
  RUBY

  FAKE_FZF = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    option = ->(name) { ARGV.find { it.start_with?("--#{name}=") }.split("=", 2).last }
    plain = ->(text) { text.gsub(/\e\[[\d;]*m/, "") }
    typed, menu = File.read(File.join(__dir__, "typed")), STDIN.read.lines(chomp: true)
    rows = menu.map { plain.(it).split("\t") }
    chosen = typed == "(Esc)" ? nil : rows.find { it.first.downcase.include?(typed.downcase) }
    cursor = chosen || rows.first
    label_command = option["bind"][/transform-preview-label\((printf[^)]*)\)/, 1].sub("{3}", cursor[2].inspect)
    preview = IO.popen({ "FZF_PREVIEW_LINES" => "#{ENV.fetch('PREVIEW_ROWS')}" }, ["sh", "-c", option["preview"].sub("{2}", cursor[1])], &:read)
    warn plain.(option["header"]), option["prompt"] + typed
    rows.each { warn "#{it.equal?(cursor) ? '>' : ' '} #{it.first}" }
    warn "──#{IO.popen(['sh', '-c', label_command], &:read)}──"
    warn preview unless preview.empty?
    warn plain.(option["footer"])
    exit 130 unless chosen
    print menu[rows.index(chosen)] + "\n"
  RUBY

  FAKE_NVIM = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    warn "nvim #{ARGV.first(2).join(' ')}", File.read(ARGV.last)
  RUBY

  def initialize(state)
    super()
    state = Array(state)
    write("bin/hc", FAKE_HC, executable: true)
    write("bin/fzf", FAKE_FZF, executable: true)
    write("bin/nvim", FAKE_NVIM, executable: true)
    write("bin/hc.json", { terminals: terminals_of(state), screens: screens_of(state), broken: state.any?(/\A故障/) }.to_json)
    FileUtils.ln_s(PEEK_AGENT, path("bin/peek-agent"))
  end

  def before_command(expected_screen)
    write("bin/typed", expected_screen.filter_map { it[%r{\A/ (.+)}, 1] }.first.to_s)
  end

  def run(command, env: {}, chdir: @root, input: nil)
    super(command, env: { "HC_TERMINAL_ID" => nil, "PREVIEW_ROWS" => PREVIEW_ROWS.to_s }.merge(env), chdir:, input:)
  end

  private

  def terminals_of(state)
    finished = state.grep(/\A終わり/).map { it.split(/\s{2,}/) }.to_h { |_, address, ago, message| [address, [ago.to_i * 60, message]] }
    state.grep(/\A端末/).map do |line|
      _, address, agent, *pairs = line.split(/\s{2,}/)
      fields = pairs.to_h { it.split("=", 2) }.transform_keys { TERMINAL_KEYS.fetch(it) }
      seconds, message = finished[address]
      { address:, agent:, state: fields.key?("exited") ? "exited" : "live", where: fields["where"], name: fields["name"], status: fields["status"],
        labels: { name: fields["label_name"] }.compact, title: fields["title"], msg: message,
        status_ms: seconds && ((Time.now.to_f - seconds) * 1000).to_i }.compact
    end
  end

  def screens_of(state)
    state.filter_map { it.match(/\A画面\s+(\S+)\s+\|(.*)\z/)&.captures }.group_by(&:first).transform_values { |rows| rows.map(&:last) }
  end
end
