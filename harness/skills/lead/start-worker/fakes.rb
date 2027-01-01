FAKE_HERDR_APP = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = __dir__
  WORLD = File.join(BIN, "world.json")
  $world = JSON.parse(File.read(WORLD))

  def save = File.write(WORLD, $world.to_json)
  def record(words) = File.open(File.join(BIN, "calls.log"), "a") { it.puts(words.to_json) }

  if ARGV.first == "ls"
    spaces = $world["terminals"].group_by { it["space"] }.map do |space, in_space|
      tabs = in_space.group_by { it["tab"] }.map do |tab, in_tab|
        terminals = in_tab.map { { "terminal" => it["address"], "pane" => it["pane"] }.compact }
        { "id" => "tb-#{space}-#{tab}", "name" => tab, "terminals" => terminals }
      end
      { "id" => "sp-#{space}", "name" => space, "tabs" => tabs }
    end
    puts({ "spaces" => spaces }.to_json)
    exit
  end

  record(["herdr-app", *ARGV])
  name = ARGV[1]
  options = ARGV.drop(2).each_slice(2).to_h { |key, value| [key.delete_prefix("--"), value] }

  case name
  when "tab.new"
    space, tab = options["space"].delete_prefix("sp-"), options["name"]
    number = $world["next"]
    $world["next"] += 1
    launched = $world["launched"]
    $world["terminals"] << { "address" => "t#{number}", "pane" => "p#{number}", "space" => space, "tab" => tab, "status" => launched["status"],
                             "state" => launched["state"], "created_ms" => number, "screen" => launched["screen"], "cmd" => JSON.parse(options["argv"])[2] }
    save
    puts({ "space" => "sp-#{space}", "tab" => "tb-#{space}-#{tab}", "terminal" => "t#{number}" }.to_json)
  when "pane.rename" then puts "{}"
  end
RUBY

FAKE_HC = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = __dir__
  WORLD = File.join(BIN, "world.json")
  $world = JSON.parse(File.read(WORLD))
  $args = ARGV.dup
  $command = $args.shift

  def save = File.write(WORLD, $world.to_json)
  def record(words) = File.open(File.join(BIN, "calls.log"), "a") { it.puts(words.to_json) }
  def find(address) = $world["terminals"].find { it["address"] == address } or exit 1

  record(["hc", $command, *$args]) unless %w[get ls].include?($command)
  case $command
  when "get"
    terminal = find($args.first)
    status = terminal["status"] && { "state" => terminal["status"] }
    puts({ "address" => terminal["address"], "created_ms" => terminal["created_ms"], "state" => terminal["state"], "status" => status,
           "labels" => terminal.slice("name", "agent", "lead", "task", "worktree") }.compact.to_json)
  when "ls"
    list = $world["terminals"]
    while (index = $args.index("--label"))
      key, value = $args[index + 1].split("=", 2)
      list = list.select { it[key] == value }
      $args.slice!(index, 2)
    end
    puts({ "terminals" => list.map { it.slice("address", "state") } }.to_json)
  when "label"
    key, value = $args[1].split("=", 2)
    find($args.first)[key] = value
    save
  end
RUBY
