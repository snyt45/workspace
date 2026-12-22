require "json"
require "socket"
require_relative "../../../test/spec_helper"
require_relative "../../../test/sandbox"

FAKE_HC = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  file = File.join(__dir__, "hc.json")
  state = JSON.parse(File.read(file))
  args = ARGV.dup
  exit 1 if state["broken"] == args.first
  take = ->(name) { (index = args.index(name)) && (args.delete_at(index); args.delete_at(index)) }
  find = ->(target) { state["terminals"].find { it["address"] == target } || state["terminals"].reverse.find { it["name"] == target } or exit 1 }
  case args.shift
  when "run"
    name, cwd = take["--name"], take["--cwd"]
    labels = []
    labels << take["--label"] while args.include?("--label")
    state["terminals"] << { "address" => "t#{state["next"]}", "name" => name, "state" => "live", "created_ms" => state["next"], "cwd" => cwd, "labels" => labels.to_h { it.split("=", 2) }, "argv" => args.drop(args.index("--") + 1) }
    state["next"] += 1
  when "ls"
    all = args.delete("--all")
    wanted = []
    wanted << take["--label"] while args.include?("--label")
    shown = state["terminals"].select { |t| (all || t["state"] == "live") && wanted.all? { |w| key, value = w.split("=", 2); t["labels"][key] == value } }
    puts({ "terminals" => shown }.to_json)
  when "get" then puts find[args.first].to_json
  when "kill" then terminal = find[args.first]; terminal["state"] == "live" or exit(1); terminal["state"] = "finished"
  when "rm" then terminal = find[args.first]; terminal["state"] == "live" ? exit(1) : state["terminals"].delete(terminal)
  when "label"
    terminal = find[args.shift]
    args.each { |pair| key, value = pair.split("=", 2); terminal["labels"][key] = value }
  when "read" then puts state["screens"].fetch(args.last, "")
  end
  File.write(file, state.to_json)
RUBY

RSpec.part do
  BIN = File.join(Sandbox::DOTFILES, "harness/tools/wt/hc-bg/hc-bg")

  let(:sandbox) { Sandbox.new }
  after { @servers&.each(&:close); sandbox.cleanup }

  before do
    sandbox.write("bin/hc", FAKE_HC, executable: true)
    sandbox.write("bin/hc.json", { "terminals" => [], "screens" => { "web" => screen_output }, "next" => 9, "broken" => false }.to_json)
    FileUtils.ln_s(BIN, sandbox.path("bin/hc-bg"))
    sandbox.git_repository("shop")
    sandbox.folder("shop", "apps", "web")
    sandbox.git_repository("other")
    sandbox.folder("plain")
  end

  def hc_bg(*args, folder: "shop", env: {})
    sandbox.run(["hc-bg", *args], chdir: sandbox.path(folder), env:)
  end

  def state = JSON.parse(sandbox.read("bin/hc.json"))
  def terminals = state["terminals"]
  def set_state(changes) = sandbox.write("bin/hc.json", state.merge(changes).to_json)
  def screen_output = (1..25).map { "line #{it}\n" }.join
  def last_output = (6..25).map { "line #{it}\n" }.join

  def serve(*statuses)
    server = TCPServer.new("127.0.0.1", 0)
    (@servers ||= []) << server
    count = -1
    Thread.new { loop { client = server.accept; client.gets; client.write("HTTP/1.1 #{statuses[[count += 1, statuses.size - 1].min]}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); client.close } rescue IOError }
    server
  end

  requirement "hc-bg は、start で、打ったフォルダでコマンドを動かす端末を、プロジェクトのフォルダの札を付けて起動し、名前を出す" do
    it "git の中では一番上のフォルダ、git の外では打ったフォルダを札にする" do
      expect(hc_bg("start", "web", "yarn", "start").stdout).to eq "web\n"
      expect(hc_bg("start", "vite", "yarn", "dev", folder: "shop/apps/web").stdout).to eq "vite\n"
      expect(hc_bg("start", "solo", "yarn", folder: "plain").stdout).to eq "solo\n"
      expect(terminals.map { it.slice("name", "cwd", "labels", "argv") }).to eq [
        { "name" => "web", "cwd" => sandbox.path("shop"), "labels" => { "hc-bg" => sandbox.path("shop") }, "argv" => %w[yarn start] },
        { "name" => "vite", "cwd" => sandbox.path("shop/apps/web"), "labels" => { "hc-bg" => sandbox.path("shop") }, "argv" => %w[yarn dev] },
        { "name" => "solo", "cwd" => sandbox.path("plain"), "labels" => { "hc-bg" => sandbox.path("plain") }, "argv" => %w[yarn] },
      ]
    end
  end

  requirement "hc-bg は、stop で、プロジェクトで start した端末を止め、終わった物も含めて記録から消す" do
    it "別のプロジェクトの端末は残す" do
      hc_bg("start", "web", "yarn")
      hc_bg("start", "worker", "yarn", "jobs")
      sandbox.run(["hc", "kill", "t9"])
      hc_bg("start", "api", "rails", "s", folder: "other")
      result = hc_bg("stop", folder: "shop/apps/web")
      expect([result.exit_code, result.output]).to eq [0, ""]
      expect(terminals.map { it["name"] }).to eq ["api"]
    end
  end

  requirement "hc-bg は、restart で、どのフォルダで打っても、動いている端末を止めて同じコマンド・場所・札で起動し直す" do
    it "別のフォルダから打ちます" do
      hc_bg("start", "web", "sh", "-c", "echo it works", folder: "shop/apps/web")
      result = hc_bg("restart", "web", folder: "other")
      expect(result.stdout).to eq "web\n"
      expected = { "cwd" => sandbox.path("shop/apps/web"), "labels" => { "hc-bg" => sandbox.path("shop") }, "argv" => ["sh", "-c", "echo it works"] }
      expect(terminals.map { it.slice("state", "cwd", "labels", "argv") }).to eq [expected.merge("state" => "finished"), expected.merge("state" => "live")]
    end
  end

  requirement "hc-bg は、restart で、同じ名前の端末から、いちばん新しく start した物の通りに起動し直す" do
    it "記録の並びと created_ms の順が違っても、別の名前を除き中ほどの最新を選ぶ" do
      hc_bg("start", "web", "yarn", "start")
      sandbox.run(["hc", "kill", "t9"])
      hc_bg("start", "web", "yarn", "dev")
      hc_bg("start", "worker", "yarn", "other")
      hc_bg("start", "web", "yarn", "test")
      set_state("terminals" => terminals.map { it.merge("created_ms" => { "t9" => 200, "t10" => 300, "t11" => 400, "t12" => 100 }[it["address"]]) })
      result = hc_bg("restart", "web")
      expect(terminals.last.slice("state", "argv")).to eq("state" => "live", "argv" => %w[yarn dev])
    end
  end

  requirement "hc-bg は、restart で、起動し直す端末に hc-bg の札だけを付ける" do
    it "前の端末に付いていたほかの札を持ち越さない" do
      hc_bg("start", "web", "yarn")
      sandbox.run(["hc", "label", "web", "wt=old"])
      hc_bg("restart", "web")
      expect(terminals.last["labels"]).to eq("hc-bg" => sandbox.path("shop"))
    end
  end

  requirement "hc-bg は、hc-bg が start していない端末を restart しようとすると、理由を出して失敗する" do
    it "そのままにする" do
      sandbox.run(["hc", "run", "--bg", "--name", "web", "--label", "wt=old", "--", "yarn"])
      result = hc_bg("restart", "web")
      expect(result.exit_code).to eq 1
      expect(result.stderr).to eq "hc-bg: nothing to restart: hc has no record of a terminal named web that hc-bg started\n"
      expect(terminals.map { it["state"] }).to eq ["live"]
    end
  end

  requirement "hc-bg は、wait で、成功の状態で答えるまで試し続け、答えたら何も出さずに終わる" do
    it "503 の次に 200 が答えれば終わり、500 では失敗する" do
      ok = serve("200 OK")
      expect(hc_bg("wait", "web", "http://127.0.0.1:#{ok.addr[1]}/").then { [it.exit_code, it.output] }).to eq [0, ""]
      retried = serve("503 Error", "200 OK")
      expect(hc_bg("wait", "web", "http://127.0.0.1:#{retried.addr[1]}/", env: { "HC_BG_WAIT_SECONDS" => "5" }).then { [it.exit_code, it.output] }).to eq [0, ""]
      bad = serve("500 Error")
      result = hc_bg("wait", "web", "http://127.0.0.1:#{bad.addr[1]}/", env: { "HC_BG_WAIT_SECONDS" => "1" })
      expect([result.exit_code, result.stderr]).to eq [1, "hc-bg: no answer at http://127.0.0.1:#{bad.addr[1]}/. last output of its terminal (web):\n#{last_output}"]
    end
  end

  requirement "hc-bg は、wait で、期限までに URL が答えなければ、端末の最後の出力を出して失敗する" do
    it "答えない URL では、待つ秒数で終わる" do
      probe = TCPServer.new("127.0.0.1", 0)
      port = probe.addr[1]
      probe.close
      started = Time.now
      result = hc_bg("wait", "web", "http://127.0.0.1:#{port}/", env: { "HC_BG_WAIT_SECONDS" => "1" })
      expect(Time.now - started).to be < 30
      expect([result.exit_code, result.stderr]).to eq [1, "hc-bg: no answer at http://127.0.0.1:#{port}/. last output of its terminal (web):\n#{last_output}"]
    end
  end

  requirement "hc-bg は、hc の操作が失敗したら、失敗した操作を出して失敗する" do
    it "start と wait で、それぞれ失敗した操作を出す" do
      set_state("broken" => "run")
      start = hc_bg("start", "web", "yarn")
      expect([start.exit_code, start.stderr]).to eq [1, "hc-bg: hc run failed\n"]
      set_state("broken" => "read")
      wait = hc_bg("wait", "web", "http://127.0.0.1:1/", env: { "HC_BG_WAIT_SECONDS" => "0" })
      expect([wait.exit_code, wait.stderr]).to eq [1, "hc-bg: hc read failed\n"]
    end
  end

  requirement "hc-bg は、引数が足りないか知らない操作のとき、使い方の1行を出して失敗する" do
    it "使い方を出す" do
      failure = ->(*args) { hc_bg(*args).then { [it.exit_code, it.stderr] } }
      expect(failure["start", "web"]).to eq [1, "hc-bg: usage: hc-bg start <name> <command>...\n"]
      expect(failure["wait", "web"]).to eq [1, "hc-bg: usage: hc-bg wait <name> <url>\n"]
      expect(failure["restart"]).to eq [1, "hc-bg: usage: hc-bg restart <name>\n"]
      expect(failure["nonsense"]).to eq [1, "hc-bg: usage: hc-bg start|wait|restart|stop ... (hc-bg --help)\n"]
    end
  end
end
