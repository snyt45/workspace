class StartingState < SpecMdWorld
  START_WORKER = File.join(DOTFILES, "harness/skills/lead/start-worker/start-worker")
  CHARACTERS = { "worker" => ["moss"], "lead" => ["ace"] }
  TERMINAL_KEYS = { "場所" => "where", "札" => "name", "状態" => "status", "エージェント" => "agent" }

  WORLD =<<~'RUBY'
    require "json"

    BIN = __dir__
    WORLD_FILE = File.join(BIN, "world.json")
    $world = JSON.parse(File.read(WORLD_FILE))

    def save = File.write(WORLD_FILE, $world.to_json)
    def record(*words) = File.open(File.join(BIN, "calls.log"), "a") { it.puts(words.to_json) }
    def find_terminal(address) = $world["terminals"].find { it["address"] == address }
    def broken?(operation) = $world["broken"].include?(operation)
  RUBY

  FAKE_HC = "#!#{RbConfig.ruby}\n#{WORLD}" + <<~'RUBY'
    args = ARGV.dup
    command = args.shift
    exit 1 if broken?("hc #{command}")

    case command
    when "get"
      terminal = find_terminal(args.first) or exit(1)
      status = terminal["status"] && { "state" => terminal["status"] }
      puts({ "address" => terminal["address"], "created_ms" => terminal["created_ms"], "state" => terminal["state"], "status" => status,
             "labels" => { "name" => terminal["name"], "agent" => terminal["agent"] }.compact }.compact.to_json)
    when "ls"
      name = args[args.index("--label") + 1].split("=", 2).last
      puts({ "terminals" => $world["terminals"].select { it["name"] == name }.map { { "address" => it["address"] } } }.to_json)
    when "read"
      puts find_terminal(args.last)["screen"]
    when "label"
      record("hc", *ARGV)
      exit 1 if args[1].start_with?("agent=") && broken?("hc label agent")
      key, value = args[1].split("=", 2)
      find_terminal(args.first)[key] = value
      save
    else
      record("hc", *ARGV)
    end
  RUBY

  FAKE_HERDR_APP = "#!#{RbConfig.ruby}\n#{WORLD}" + <<~'RUBY'
    command = ARGV.shift

    if command == "ls"
      exit 1 if broken?("herdr-app ls")
      spaces = $world["terminals"].group_by { it["space"] }.map do |space, in_space|
        tabs = in_space.group_by { it["tab"] }.map do |tab, in_tab|
          terminals = in_tab.map { { "terminal" => it["address"], "pane" => (it["pane"] unless broken?("herdr-app ls pane") && it["created_ms"] >= 9), "status" => it["status"], "app" => "claude-code", "name" => it["pane_name"] } }
          { "id" => "tb-#{space}-#{tab}", "name" => tab, "terminals" => terminals }
        end
        { "id" => "sp-#{space}", "name" => space, "tabs" => tabs }
      end
      puts({ "spaces" => spaces }.to_json)
      exit
    end

    name = ARGV.shift
    options = ARGV.each_slice(2).to_h { |key, value| [key.delete_prefix("--"), value] }
    record("herdr-app", "do", name, *ARGV)
    if broken?("herdr-app do #{name}")
      puts({ "error" => "#{name} failed" }.to_json)
      exit 1
    end

    start = lambda do |space, tab, with_pane|
      number = $world["next"]
      $world["next"] += 1
      launched = $world["launched"]
      $world["terminals"] << { "address" => "t#{number}", "pane" => "p#{number}", "space" => space, "tab" => tab, "status" => launched["status"],
                               "state" => launched["state"], "created_ms" => number, "screen" => launched["screen"], "cmd" => JSON.parse(options["argv"])[2] }
      save
      puts({ "space" => "sp-#{space}", "tab" => "tb-#{space}-#{tab}", "pane" => ("p#{number}" if with_pane), "terminal" => "t#{number}" }.compact.to_json)
    end

    case name
    when "tab.new" then start.(options["space"].delete_prefix("sp-"), options["name"], false)
    when "pane.split"
      beside = $world["terminals"].find { it["pane"] == options["pane"] }
      start.(beside["space"], beside["tab"], true)
    when "pane.rename"
      $world["terminals"].find { it["pane"] == options["pane"] }["pane_name"] = options["name"]
      save
      puts "{}"
    end
  RUBY

  # 理由: 本物の statusline.rb usage は画面を読むので、試験では使用量の行をそのまま出す代わりの物を置く。「読めない」は本物と同じく失敗で終わる
  FAKE_STATUSLINE = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    usage = File.read(File.join(__dir__, "..", "bin", "usage.txt"))
    abort "statusline: no status line with a 5h or 7d field on the screen" if usage == "読めない"
    puts usage
  RUBY

  CALLS = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    require "json"
    file = File.join(__dir__, "calls.log")
    puts File.readlines(file).map { JSON.parse(it) }.map { |words| words.each_cons(2).map { |before, word| before == "--argv" ? "[launch]" : word }.then { words.first(1) + it } .join(" ") } if File.exist?(file)
  RUBY

  LAUNCHED = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    require "json"
    full = ARGV.delete("--full")
    terminal = JSON.parse(File.read(File.join(__dir__, "world.json")))["terminals"].find { it["address"] == ARGV.first }
    exec({ "PATH" => "#{__dir__}/launch:#{ENV['PATH']}", "LAUNCHED_FULL" => full }, "sh", "-c", terminal.fetch("cmd"))
  RUBY

  FAKE_CLAUDE = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    lines = ARGV.last.lines(chomp: true)
    puts "cwd: #{Dir.pwd}", "#{File.basename($0)} #{ARGV[0..-2].join(' ')}"
    if ENV["LAUNCHED_FULL"]
      puts lines
    else
      last_rule = lines.rindex { it.include?("hc send") } || lines.rindex { it.include?("作業者は、いつも") }
      puts lines.first(last_rule + 1).grep(/\Aあなたは|チェックアウト|分けた場所|hc send/), "--", lines.drop(last_rule + 1).drop_while(&:empty?)
    end
  RUBY

  def initialize(state)
    super()
    state = Array(state)
    write("bin/hc", FAKE_HC, executable: true)
    write("bin/herdr-app", FAKE_HERDR_APP, executable: true)
    write("bin/calls", CALLS, executable: true)
    write("bin/launched", LAUNCHED, executable: true)
    write("bin/launch/claude", FAKE_CLAUDE, executable: true)
    write("bin/launch/claude-go", FAKE_CLAUDE, executable: true)
    write(".claude/statusline.rb", FAKE_STATUSLINE, executable: true)
    write("bin/usage.txt", state.grep(/\A使用量/).map { it.split(/\s{2,}/, 2).last }.first || "5h 0% 7d 0%")
    write("bin/world.json", { terminals: terminals_of(state), launched: launched_of(state), next: 9, broken: state.grep(/\A故障/).map { it.split(/\s{2,}/, 2).last } }.to_json)
    write(".config/herdr-app/mods/agent-cards/characters.json", { characters: characters_of(state) }.to_json)
    FileUtils.ln_s(START_WORKER, path("bin/start-worker"))
    folder("repo")
    folder("worktrees", "repo-b")
  end

  def command_env = { "HC_TERMINAL_ID" => nil, "HOME" => root, "CLAUDE_GO" => nil }

  def steady(line) = line.gsub(root, "<場所>")

  private

  def terminals_of(state)
    state.grep(/\A端末/).each_with_index.map do |line, index|
      _, address, pane, *pairs = line.split(/\s{2,}/)
      fields = pairs.to_h { it.split("=", 2) }.transform_keys { TERMINAL_KEYS.fetch(it) }
      space, tab = fields["where"].split(" / ", 2)
      { address:, pane:, space:, tab:, name: fields["name"], agent: fields["agent"], status: fields["status"] || "idle", state: "live", created_ms: index + 1, screen: "" }.compact
    end
  end

  def launched_of(state)
    result = state.grep(/\A起動の結果/).map { it.split(/\s{2,}/).last }.first || "working"
    screen = state.grep(/\A起動の画面/).map { it[/\|(.*)\z/, 1] }.join("\n")
    result == "終了" ? { status: nil, state: "exited", screen: } : { status: result, state: "live", screen: }
  end

  def characters_of(state)
    names = state.grep(/\A名前/).map { it.split(/\s{2,}/) }.to_h { |_, role, *list| [role, list] }
    CHARACTERS.merge(names).flat_map { |role, list| list.map { { name: it, role: } } }
  end
end
