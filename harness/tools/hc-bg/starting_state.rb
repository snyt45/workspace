require "socket"

class StartingState < SpecMdWorld
  HC_BG = File.join(DOTFILES, "harness/tools/hc-bg/hc-bg")
  # 理由: 本物の hc の代わりに、端末の記録だけを持つ。番号を t9 から振るのは、t10 が t9 より文字の順で前になるため
  FAKE_HC = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    require "json"
    
    ROOT = File.dirname(__dir__)
    FILE = File.join(__dir__, "hc.json")
    state = JSON.parse(File.read(FILE))
    exit 1 if state["broken"]
    terminals = state["terminals"]
    args = ARGV.dup
    command = args.shift

    def take(args, name)
      index = args.index(name) or return nil
      args.delete_at(index)
      args.delete_at(index)
    end

    def take_each(args, name) = Array.new(args.count(name)) { take(args, name) }
    def take_flag(args, name) = !args.delete(name).nil?

    def find(terminals, target)
      terminals.find { it["address"] == target } ||
        terminals.find { it["name"] == target && it["state"] == "live" } ||
        terminals.reverse.find { it["name"] == target } || exit(1)
    end

    case command
    when "run"
      argv = args.slice!(args.index("--")..).drop(1)
      name, cwd = take(args, "--name"), take(args, "--cwd") || Dir.pwd
      labels = take_each(args, "--label").to_h { it.split("=", 2) }
      terminals << { "address" => "t#{state["next"]}", "name" => name, "state" => "live", "created_ms" => state["next"], "argv" => argv, "cwd" => cwd, "labels" => labels }
      state["next"] += 1
    when "ls"
      all, table = take_flag(args, "--all"), take_flag(args, "--table")
      wanted = take_each(args, "--label").map { it.split("=", 2) }
      shown = terminals.select { |terminal| (all || terminal["state"] == "live") && wanted.all? { |key, value| terminal["labels"][key] == value } }
      if table
        rows = [%w[ADDRESS NAME STATE FOLDER LABELS COMMAND]] + shown.map do
          [it["address"], it["name"], it["state"], it["cwd"], it["labels"].map { |key, value| "#{key}=#{value}" }.join(","), it["argv"].map { |word| word.match?(/\s/) ? "'#{word}'" : word }.join(" ")]
        end
        rows = rows.map { |row| row.map { it.gsub("#{ROOT}/", "") } }
        widths = (0..4).map { |i| rows.map { it[i].size }.max }
        rows.each { |row| puts row.each_with_index.map { |cell, i| i < 5 ? cell.ljust(widths[i]) : cell }.join("  ") }
      else
        puts({ "terminals" => shown.map { it.slice("address", "name", "state", "cwd") } }.to_json)
      end
    when "get"
      puts find(terminals, args.first).to_json
    when "kill"
      terminal = find(terminals, args.first)
      exit 1 unless terminal["state"] == "live"
      terminal["state"] = "finished"
    when "rm"
      terminals.delete(find(terminals, args.first))
    when "label"
      terminal = find(terminals, args.shift)
      args.each do |pair|
        key, value = pair.split("=", 2)
        value.empty? ? terminal["labels"].delete(key) : terminal["labels"][key] = value
      end
    when "read"
      take(args, "--lines")
      puts state["screens"].fetch(args.first, [])
    end
    File.write(FILE, state.to_json)
  RUBY

  def initialize(state)
    super()
    state = Array(state)
    write("bin/hc", FAKE_HC, executable: true)
    write("bin/hc.json", { terminals: [], screens: screens_of(state), broken: state.any?(/\A故障/), next: 9 }.to_json)
    FileUtils.ln_s(HC_BG, path("bin/hc-bg"))
    @project = git_repository("shop")
    folder("shop", "apps", "web")
    git_repository("other")
    folder("plain")
    start_server
  end

  def cleanup
    @server&.close
    super
  end

  def run(command, env: {}, chdir: @project, input: nil) = super(command, env: { "PORT" => @server.addr[1].to_s }.merge(env), chdir:, input:)

  private

  def screens_of(state)
    state.grep(/\A画面/).map { it.split(/\s{2,}/, 3) }.group_by { |_, name, _| name }.transform_values { |rows| rows.map(&:last) }
  end

  def start_server
    @server = TCPServer.new("127.0.0.1", 0)
    Thread.new do
      loop do
        client = @server.accept
        client.gets
        client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
        client.close
      end
    rescue IOError
      nil
    end
  end
end
