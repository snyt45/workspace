FAKE_HERDR_APP = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = __dir__
  WORLD = File.join(BIN, "world.json")
  $world = JSON.parse(File.read(WORLD))

  def save = File.write(WORLD, $world.to_json)
  def record(words) = File.open(File.join(BIN, "calls.log"), "a") { it.puts(words.to_json) }

  if ARGV.first == "ls"
    (puts "null"; exit) if $world["broken"].include?("herdr-app ls")
    spaces = $world["terminals"].group_by { it["space"] }.map do |space, in_space|
      tabs = in_space.group_by { it["tab"] }.map do |tab, in_tab|
        hidden = ->(terminal) { $world["broken"].include?("herdr-app ls pane") && terminal["created_ms"] >= 9 }
        terminals = in_tab.map { { "terminal" => it["address"], "pane" => (it["pane"] unless hidden.(it)) }.compact }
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
  if $world["broken"].include?("herdr-app do #{name}")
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
    puts({ "space" => "sp-#{space}", "tab" => "tb-#{space}-#{tab}", "terminal" => "t#{number}", "pane" => ("p#{number}" if with_pane) }.compact.to_json)
  end

  case name
  when "tab.new" then start.(options["space"].delete_prefix("sp-"), options["name"], false)
  when "pane.split"
    beside = $world["terminals"].find { it["pane"] == options["pane"] }
    start.(beside["space"], beside["tab"], true)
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

  record(["hc", $command, *$args]) unless %w[get ls read].include?($command)
  case $command
  when "get"
    exit 1 if $world["broken"].include?("hc get")
    terminal = find($args.first)
    status = terminal["status"] && { "state" => terminal["status"] }
    puts({ "address" => terminal["address"], "created_ms" => terminal["created_ms"], "state" => terminal["state"], "status" => status,
           "labels" => terminal.slice("name", "agent", "lead", "task", "worktree") }.compact.to_json)
  when "ls"
    key, value = $args[$args.index("--label") + 1].split("=", 2)
    puts({ "terminals" => $world["terminals"].select { it[key] == value }.map { { "address" => it["address"] } } }.to_json)
  when "read"
    exit 1 if $world["broken"].include?("hc read")
    puts find($args.last)["screen"]
  when "send" then find($args.first)
  when "label"
    exit 1 if $world["broken"].include?("hc label") || ($args[1].start_with?("agent=") && $world["broken"].include?("hc label agent")) || ($args[1].start_with?("gate=") && $world["broken"].include?("hc label gate"))
    key, value = $args[1].split("=", 2)
    find($args.first)[key] = value
    save
  end
RUBY
