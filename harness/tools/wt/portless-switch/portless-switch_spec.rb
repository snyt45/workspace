require "json"
require_relative "../../../test/spec_helper"
require_relative "../../../test/sandbox"

FAKE_PORTLESS = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  file = File.join(__dir__, "state.json")
  state = JSON.parse(File.read(file))
  exit 1 if state["broken"] == ARGV.first
  case ARGV
  in ["list", "--json"] then puts({ routes: state["apps"] + state["aliases"].values }.to_json)
  in ["alias", "--remove", name] then state["aliases"].delete(name) or exit 1
  in ["alias", name, "80", "--upstream", %r{\Ahttp://} => url]
    host = url.delete_prefix("http://")
    state["aliases"][name] = { hostname: "#{name}.localhost", port: 80, pid: 0, upstream: { tls: false, host: host.include?(":") ? host : "#{host}:80" } }
  in ["alias", name, /\A\d+\z/ => port] then state["aliases"][name] = { hostname: "#{name}.localhost", port: port.to_i, pid: 0 }
  end
  File.write(file, state.to_json)
RUBY

FAKE_FZF = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  typed, menu = File.read(File.join(__dir__, "typed")), STDIN.read
  exit 130 if typed == "(Esc)"
  print menu.lines.find { it.include?(" #{typed} ") }
RUBY

RSpec.part do
  BIN = File.join(Sandbox::DOTFILES, "harness/tools/wt/portless-switch/portless-switch")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    sandbox.write("bin/portless", FAKE_PORTLESS, executable: true)
    sandbox.write("bin/fzf", FAKE_FZF, executable: true)
    sandbox.write("bin/state.json", base_state.to_json)
    FileUtils.ln_s(BIN, sandbox.path("bin/portless-switch"))
  end

  def app(hostname, registered_at)
    { hostname:, port: 4000 + registered_at, pid: 100 + registered_at, registeredAt: registered_at }
  end

  def base_state(broken: false)
    apps = [["main.api.localhost", 0], ["a.api.localhost", 1], ["b.api.localhost", 3], ["c.api.localhost", 2], ["a.web.toypo.localhost", 4]].map { app(*it) }
    aliases = { "api" => { hostname: "api.localhost", port: 80, pid: 0, upstream: { tls: false, host: "main.api.localhost:80" } } }
    { apps:, aliases:, broken: }
  end

  def set_state(state) = sandbox.write("bin/state.json", state.to_json)

  def switch(*args)
    sandbox.run(["portless-switch", *args])
  end

  def list_lines
    switch.stdout.lines.map { it.split.join(" ") }
  end

  def alias_of(name) = JSON.parse(sandbox.read("bin/state.json"))["aliases"][name]

  requirement "portless-switch は、worktree の名前を渡すと、接続先を指定された worktree のサーバーに変える" do
    it "名前ごとの接続先を変え、一覧にも出す" do
      expect(switch("api", "b").stdout).to eq "http://api.localhost -> http://b.api.localhost\n"
      expect(switch("web.toypo", "a").stdout).to eq "http://web.toypo.localhost -> http://a.web.toypo.localhost\n"
      expect(list_lines).to eq ["http://api.localhost -> http://b.api.localhost", "http://web.toypo.localhost -> http://a.web.toypo.localhost"]
    end
  end

  requirement "portless-switch は、URL を渡すと、サーバーが起動しているかを確かめずに、接続先を渡された URL に変える" do
    it "起動していないポートと、ほかのホストの URL にも変える" do
      expect(switch("api", "http://localhost:3000").stdout).to eq "http://api.localhost -> http://localhost:3000\n"
      expect(alias_of("api")).to eq("hostname" => "api.localhost", "port" => 3000, "pid" => 0)
      expect(switch("web.toypo", "http://dev.local:8080/").stdout).to eq "http://web.toypo.localhost -> http://dev.local:8080\n"
      expect(list_lines).to eq ["http://api.localhost -> http://localhost:3000", "http://web.toypo.localhost -> http://dev.local:8080"]
    end
  end

  requirement "portless-switch は、URL の名前だけを渡すと、一覧で選ばれた worktree に接続先を変える" do
    it "一覧で b を選ぶ" do
      sandbox.write("bin/typed", "b")
      expect(switch("api").stdout).to eq "http://api.localhost -> http://b.api.localhost\n"
      expect(list_lines).to eq ["http://api.localhost -> http://b.api.localhost", "http://web.toypo.localhost -> (not set)"]
    end
  end

  requirement "portless-switch は、一覧で選ばずに Esc を押すと、接続先を変えずに失敗で終わる" do
    it "Esc では一覧の選択をやめる" do
      sandbox.write("bin/typed", "(Esc)")
      result = switch("api")
      expect(result.exit_code).to eq 1
      expect(result.stdout).to eq ""
      expect(result.stderr).to eq ""
      expect(list_lines).to eq ["http://api.localhost -> http://main.api.localhost", "http://web.toypo.localhost -> (not set)"]
    end
  end

  requirement "portless-switch は、止める worktree が接続先のとき、最後に起動した別の worktree に接続先を変える" do
    it "main を止めると、並びの先頭でも末尾でもない最後に起動した b に移る" do
      aliases = base_state[:aliases].merge("a.api" => { hostname: "a.api.localhost", port: 80, pid: 0, upstream: { tls: false, host: "example.com:80" } })
      set_state(base_state.merge(aliases:))
      result = switch("api", "--stopped", "main")
      expect(result.stdout).to eq "http://api.localhost -> http://b.api.localhost\n"
      expect(list_lines).to eq ["http://a.api.localhost -> http://localhost:4001", "http://api.localhost -> http://b.api.localhost", "http://web.toypo.localhost -> (not set)"]
    end
  end

  requirement "portless-switch は、止める worktree が接続先で、ほかに起動中の worktree が無いとき、接続先を外す" do
    it "main だけが起動している" do
      set_state(base_state.merge(apps: [app("main.api.localhost", 0)]))
      result = switch("api", "--stopped", "main")
      expect(result.stdout).to eq "http://api.localhost -> (not set)\n"
      expect(list_lines).to eq ["http://api.localhost -> (not set)"]
    end
  end

  requirement "portless-switch は、止める worktree が接続先でないとき、接続先を変えない" do
    it "a を止めても main のまま" do
      result = switch("api", "--stopped", "a")
      expect(result).to be_success
      expect(result.output).to eq ""
      expect(list_lines).to eq ["http://api.localhost -> http://main.api.localhost", "http://web.toypo.localhost -> (not set)"]
    end
  end

  requirement "portless-switch は、引数なしで実行すると、URL ごとの接続先を一覧に出す" do
    it "接続先があって起動中の worktree が無い名前も出し、接続先の無い URL は (not set) と出す" do
      aliases = base_state[:aliases].merge("docs" => { hostname: "docs.localhost", port: 80, pid: 0, upstream: { tls: false, host: "example.com:80" } })
      set_state(base_state.merge(aliases:))
      expect(list_lines).to eq ["http://api.localhost -> http://main.api.localhost", "http://docs.localhost -> http://example.com", "http://web.toypo.localhost -> (not set)"]
    end
  end

  requirement "portless-switch は、接続先を変えられないとき、理由を出して失敗し、接続先を変えない" do
    it "無い worktree・無い名前・形の違う URL は断る" do
      gone = switch("api", "gone")
      expect(gone.exit_code).to eq 1
      expect(gone.stderr).to eq "portless-switch: gone is not a running worktree of http://api.localhost\n"
      missing = switch("admin")
      expect(missing.exit_code).to eq 1
      expect(missing.stderr).to eq "portless-switch: no running worktree of http://admin.localhost\n"
      usage = "portless-switch: usage: portless-switch [<name> [<worktree> | <url> | --stopped <worktree>]]\n"
      expect(switch("api", "https://example.com").stderr).to eq usage
      expect(switch("api", "http://localhost:3000/path").stderr).to eq usage
      expect(list_lines).to eq ["http://api.localhost -> http://main.api.localhost", "http://web.toypo.localhost -> (not set)"]
    end
  end

  requirement "portless-switch は、portless が失敗したら、失敗した操作を出して失敗する" do
    it "一覧の取得と接続先の変更で、それぞれ失敗した操作を出す" do
      set_state(base_state(broken: "list"))
      result = switch("api", "b")
      expect([result.exit_code, result.stderr]).to eq [1, "portless-switch: portless list failed\n"]
      set_state(base_state(broken: "alias"))
      result = switch("api", "b")
      expect([result.exit_code, result.stderr]).to eq [1, "portless-switch: portless alias failed\n"]
    end
  end
end
