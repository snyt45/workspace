class StartingState < SpecMdWorld
  PORTLESS_SWITCH = File.join(DOTFILES, "harness/tools/wt/portless-switch/portless-switch")
  FAKE_PORTLESS = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    require "json"
    FILE = File.join(__dir__, "state.json")
    state = JSON.parse(File.read(FILE))
    exit 1 if state["broken"]
    case ARGV
    in ["list", "--json"] then puts({ routes: state["apps"] + state["aliases"].values }.to_json)
    in ["alias", "--remove", name] then state["aliases"].delete(name) or exit 1
    in ["alias", name, "80", "--upstream", %r{\Ahttp://} => url]
      state["aliases"][name] = { hostname: "#{name}.localhost", port: 80, pid: 0, upstream: { tls: false, host: url.delete_prefix("http://") } }
    in ["alias", name, /\A\d+\z/ => port] then state["aliases"][name] = { hostname: "#{name}.localhost", port: port.to_i, pid: 0 }
    end
    File.write(FILE, state.to_json)
  RUBY
  FAKE_FZF = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    option = ->(name) { ARGV.find { it.start_with?("--#{name}=") }.split("=", 2).last }
    typed, menu = File.read(File.join(__dir__, "typed")), STDIN.read
    warn option["header"], option["prompt"] + typed, menu
    exit 130 if typed == "(Esc)"
    print menu.lines.find { it.include?(" #{typed} ") }
  RUBY

  def initialize(state)
    super()
    write("bin/portless", FAKE_PORTLESS, executable: true)
    write("bin/fzf", FAKE_FZF, executable: true)
    FileUtils.ln_s(PORTLESS_SWITCH, path("bin/portless-switch"))
    apps = state.grep(/\A起動/).map.with_index { |line, i| { hostname: line[%r{http://(\S+)}, 1], port: 4000 + i, pid: 100 + i, registeredAt: i } }
    write("bin/state.json", { apps: apps.sort_by { it[:hostname] }, aliases: {}, broken: state.any?(/\A故障/) }.to_json)
    state.grep(/\A接続/) { |line| run(["portless", "alias", line[%r{http://(\S+)\.localhost ->}, 1], "80", "--upstream", line[/-> (\S+)/, 1]]) }
  end

  def before_command(expected_screen)
    write("bin/typed", expected_screen.filter_map { it[/\A\S+> (.+)/, 1] }.first.to_s)
  end
end
