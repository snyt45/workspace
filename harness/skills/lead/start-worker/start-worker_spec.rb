require "json"
require_relative "../../../test/spec_helper"
require_relative "../../../test/sandbox"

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
           "labels" => terminal.slice("name", "agent", "lead") }.compact.to_json)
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

FAKE_AGENT = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  File.open(File.join(__dir__, "launched.jsonl"), "a") do |file|
    file.puts({ "agent" => File.basename($0), "argv" => ARGV, "cwd" => Dir.pwd }.to_json)
  end
RUBY

FAKE_STATUSLINE = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  abort unless ARGV == ["pace"]
  file = File.join(__dir__, "pace.json")
  File.exist?(file) ? puts(File.read(file)) : abort
RUBY

RSpec.part do
  BIN = File.join(Sandbox::DOTFILES, "harness/skills/lead/start-worker/start-worker")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  before do
    sandbox.write("bin/herdr-app", FAKE_HERDR_APP, executable: true)
    sandbox.write("bin/hc", FAKE_HC, executable: true)
    sandbox.write("bin/claude", FAKE_AGENT, executable: true)
    sandbox.write("bin/cxgo", FAKE_AGENT, executable: true)
    sandbox.write(".sandbox-home/.claude/statusline.rb", FAKE_STATUSLINE, executable: true)
    File.symlink(BIN, sandbox.path("bin/start-worker"))
    sandbox.folder("repo")
    sandbox.folder("worktrees", "repo-b")
    set_world
  end

  def lead(name: "mina")
    { "address" => "t1", "pane" => "p1", "space" => "app", "tab" => "lead", "name" => name, "status" => "idle", "state" => "live", "created_ms" => 1, "screen" => "" }.compact
  end

  def terminal(address, pane, space: "app", tab: "workers app", name: nil, created: 2, status: "idle", state: "live", screen: "")
    { "address" => address, "pane" => pane, "space" => space, "tab" => tab, "name" => name, "status" => status,
      "state" => state, "created_ms" => created, "screen" => screen }.compact
  end

  def set_world(terminals: [lead], characters: { "worker" => ["moss"], "lead" => ["ace"] }, broken: [], launched: {})
    sandbox.write("bin/world.json", { "terminals" => terminals, "next" => 9, "broken" => broken,
                                      "launched" => { "status" => "working", "state" => "live", "screen" => "" }.merge(launched) }.to_json)
    sandbox.write(".sandbox-home/.config/herdr-app/mods/agent-cards/characters.json",
                  { "characters" => characters.flat_map { |role, names| names.map { |name| { "name" => name, "role" => role } } } }.to_json)
    %w[bin/calls.log bin/launched.jsonl].each { File.delete(sandbox.path(it)) if File.exist?(sandbox.path(it)) }
  end

  def start_worker(*args, input: "作業A", env: {})
    sandbox.run([sandbox.path("bin/start-worker"), *args], input:, env: { "HC_TERMINAL_ID" => "t1" }.merge(env))
  end

  def calls
    file = sandbox.path("bin/calls.log")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it) } : []
  end

  def do_calls = calls.select { |call| call[0] == "herdr-app" && call[1] == "do" }
  def do_call(name) = do_calls.find { |call| call[2] == name }
  def hc_calls = calls.select { |call| call[0] == "hc" }
  def options_of(call) = call.drop(3).each_slice(2).to_h { |key, value| [key.delete_prefix("--"), value] }

  def launch!
    call = do_calls.find { |it| %w[tab.new pane.split].include?(it[2]) } or raise "no launch call"
    sandbox.run(["sh", "-c", JSON.parse(options_of(call)["argv"])[2]])
    JSON.parse(sandbox.read("bin/launched.jsonl").lines.last)
  end

  def expect_left_running
    expect(do_calls.map { |call| call[2] }).to eq %w[tab.new pane.rename]
    expect(hc_calls.map { |call| call[1] }).to eq %w[label label label label]
  end

  requirement "start-worker は、workers タブが無いとき、タブを作って作業者を立て、名前を付ける" do
    it "タブを作り、名前と agent の札を付け、終わっても届いたとみなす" do
      set_world(launched: { "status" => "done" })
      result = start_worker("repo")
      expect(result.exit_code).to eq(0), result.output
      expect(result.stdout).to eq "name: moss\nterminal: t9\npane: p9\ntask: delivered\nagent cxgo (claude の使用量か戻る時刻が読めない: statusline.rb pace が失敗 (cxgo の枠も不明): exit 1)\n"
      expect(options_of(do_call("tab.new")).slice("space", "name", "focus")).to eq("space" => "sp-app", "name" => "workers app", "focus" => "false")
      expect(options_of(do_call("pane.rename"))).to eq("pane" => "p9", "name" => "moss")
      expect(hc_calls.map { |call| call.drop(1) }).to eq [["label", "t9", "name=moss"], ["label", "t9", "lead=t1"], ["label", "t9", "agent=cxgo"], ["label", "t9", "worktree=repo"]]
      expect(launch!["cwd"]).to eq sandbox.path("repo")
    end
  end

  requirement "start-worker は、2体目から6体目を、右・下・下・下・下の順にペインを割って立てる" do
    it "作業者の数で分割の向きと基準のペインを選び、タブは作らない" do
      workers = [
        [terminal("t2", "p2", name: "fizz", created: 2)],
        [terminal("t2", "p2", name: "fizz", created: 2), terminal("t3", "p3", name: "kai", created: 3)],
        [terminal("t2", "p2", name: "fizz", created: 2), terminal("t3", "p3", name: "kai", created: 3), terminal("t4", "p4", name: "pip", created: 4)],
        (2..5).map { |i| terminal("t#{i}", "p#{i}", name: "a#{i}", created: i) },
        (2..6).map { |i| terminal("t#{i}", "p#{i}", name: "a#{i}", created: i) },
      ]
      expected = [%w[p2 right], %w[p2 down], %w[p3 down], %w[p4 down], %w[p5 down]]
      workers.zip(expected).each do |existing, (pane, direction)|
        set_world(terminals: [lead, *existing])
        expect(start_worker("repo").exit_code).to eq 0
        expect(do_call("tab.new")).to be_nil
        expect(options_of(do_call("pane.split")).slice("pane", "direction")).to eq("pane" => pane, "direction" => direction)
      end
    end
  end

  requirement "start-worker は、ほかの space の作業者を数えず、同じ space に6体いれば何も立てずに失敗する" do
    it "別の space に6体いても立て、同じ space に6体いればいる名前を出して断る" do
      other = (2..7).map { |i| terminal("t#{i}", "p#{i}", space: "web", tab: "workers web", name: "a#{i}", created: i) }
      set_world(terminals: [lead, *other])
      expect(start_worker("repo").exit_code).to eq 0
      full = (2..7).map { |i| terminal("t#{i}", "p#{i}", name: %w[fizz kai pip bo lu rin][i - 2], created: i) }
      set_world(terminals: [lead, *full])
      result = start_worker("repo")
      expect(result.exit_code).to eq 1
      expect(result.stderr).to eq "start-worker: app already has 6 workers: fizz, kai, pip, bo, lu, rin\n"
      expect(calls).to eq []
    end
  end

  requirement "start-worker は、作業者かリードの名前に空きが無ければ、何も立てず何も付けずに失敗する" do
    it "別の space の端末が使っている名前の候補しか無ければ、herdr-app も hc label も呼ばない" do
      set_world(terminals: [lead, terminal("t2", "p2", space: "web", tab: "workers web", name: "fizz")], characters: { "worker" => ["fizz"], "lead" => ["ace"] })
      worker = start_worker("repo")
      expect([worker.exit_code, worker.stderr]).to eq [1, "start-worker: no free worker name\n"]
      expect(calls).to eq []
      set_world(terminals: [lead(name: nil), terminal("t2", "p2", space: "web", tab: "lead", name: "zed")], characters: { "worker" => ["moss"], "lead" => ["zed"] })
      shared = start_worker("repo")
      expect([shared.exit_code, shared.stderr]).to eq [1, "start-worker: no free lead name\n"]
      expect(calls).to eq []
    end
  end

  requirement "start-worker は、リードに名前が無いとき、リードにも名前を付けてから作業者を立てる" do
    it "リードのペインと端末に名前を付け、リードの名前を作業者の決まりに入れる" do
      set_world(terminals: [lead(name: nil)])
      result = start_worker("repo")
      expect(result.exit_code).to eq 0
      expect(result.stderr).to eq "start-worker: named the lead ace\n"
      expect(calls.map { |call| call[0, 3] }).to eq [["herdr-app", "do", "pane.rename"], ["hc", "label", "t1"], ["herdr-app", "do", "tab.new"],
                                                     ["herdr-app", "do", "pane.rename"], ["hc", "label", "t9"], ["hc", "label", "t9"], ["hc", "label", "t9"], ["hc", "label", "t9"]]
      expect(options_of(do_calls.first)).to eq("pane" => "p1", "name" => "ace")
      expect(launch!["argv"].last).to start_with("あなたは作業者です。リードは ace（t1）です。")
    end
  end

  requirement "start-worker は、herdr の外・知らない端末・無いフォルダ・空の文では、何も立てず理由を出して失敗する" do
    it "理由を1行に出し、herdr-app も hc も呼ばない" do
      no_herdr = start_worker("repo", env: { "HC_TERMINAL_ID" => nil })
      expect([no_herdr.exit_code, no_herdr.stderr]).to eq [1, "start-worker: not inside herdr (HC_TERMINAL_ID is not set)\n"]
      unknown = start_worker("repo", env: { "HC_TERMINAL_ID" => "t77" })
      expect([unknown.exit_code, unknown.stderr]).to eq [1, "start-worker: terminal t77 is not in any herdr space\n"]
      missing = start_worker("nowhere")
      expect([missing.exit_code, missing.stderr]).to eq [1, "start-worker: no such folder: #{sandbox.path('nowhere')}\n"]
      empty = start_worker("repo", input: "")
      expect([empty.exit_code, empty.stderr]).to eq [1, "start-worker: no task on stdin\n"]
      expect(calls).to eq []
    end
  end

  requirement "start-worker は、引数が足りないか知らないとき、使い方の1行を出して失敗する" do
    it "引数なし・知らない選択肢・多すぎる引数・--frame と --separate だけのとき、同じ使い方の1行を出す" do
      usage = "start-worker: usage: start-worker [--separate] [--claude] [--model <alias>] [--task <number>] <folder> (start-worker --help)\n"
      results = [start_worker, start_worker("--x", "repo"), start_worker("--sep", "repo"), start_worker("--help", "repo"),
                 start_worker("--model=opus", "repo"), start_worker("a", "b"), start_worker("--frame", "--separate"), start_worker("--task")]
      expect(results.map { |result| [result.exit_code, result.stderr] }).to all(eq [1, usage])
      expect(calls).to eq []
    end
  end

  requirement "start-worker は、共有の場所では共有の行を、--separate では分けた場所の行を決まりに入れる" do
    it "場所を分けた時だけ共有の行を分けた場所の行に替え、連絡先にリードの番号を入れる" do
      shared = start_worker("repo")
      expect(shared.exit_code).to eq 0
      shared_prompt = launch!["argv"].last
      expect(shared_prompt).to include("あなたは作業者です。リードは mina（t1）です。", "- チェックアウトをほかの作業者と共有している",
                                       "- ユーザーの見ている space も動かさない。連絡は hc send t1 でする。")
      expect(shared_prompt).not_to include("分けた場所")
      set_world
      separate = start_worker("--separate", "worktrees/repo-b")
      expect(separate.exit_code).to eq 0
      launched = launch!
      expect(launched["argv"].last).to include("- ほかの作業者と分けた場所 #{sandbox.path('worktrees/repo-b')} で作業する")
      expect(launched["argv"].last).not_to include("チェックアウトをほかの作業者と共有している")
      expect(launched["cwd"]).to eq sandbox.path("worktrees/repo-b")
    end
  end

  requirement "start-worker は、作業の文を、引用符・$・バッククォート・改行を変えずに決まりの後ろに付ける" do
    it "決まりの後ろに、渡した文を変えずに付ける" do
      task = "it's \"q\" $HOME `x`\n2行目"
      expect(start_worker("repo", input: task).exit_code).to eq 0
      prompt = launch!["argv"].last
      expect(prompt).to start_with("あなたは作業者です。")
      expect(prompt).to end_with("\n#{task}")
    end
  end

  requirement "start-worker は、--model で渡した別名で作業者を起動し、既定の別名は sonnet にする" do
    it "既定は sonnet で、--model opus なら opus で起動する" do
      expect(start_worker("repo").exit_code).to eq 0
      expect(launch!["argv"]).to include("--permission-mode", "auto", "--model", "sonnet")
      set_world
      expect(start_worker("--model", "opus", "repo").exit_code).to eq 0
      expect(launch!["argv"]).to include("--permission-mode", "auto", "--model", "opus")
    end
  end

  requirement "start-worker は、--frame で、何も立てずに、名前と連絡先を空欄にした決まりの文を出す" do
    it "名前と連絡先を空欄にし、共有の行を出して、何も呼ばない" do
      frame = start_worker("--frame", env: { "HC_TERMINAL_ID" => nil })
      expect(frame.exit_code).to eq 0
      expect(frame.stdout).to include("あなたは作業者です。リードは <名前>（<連絡先>）です。", "- チェックアウトをほかの作業者と共有している")
      expect(frame.stdout).not_to include("hc send")
      expect(calls).to eq []
    end
  end

  requirement "start-worker は、コードを書く前に、リポジトリの CLAUDE.md とリンク先の決まりを読むように、作業者に求める" do
    it "--frame の決まりにも入れる" do
      expect(start_worker("--frame").stdout.lines.grep(/コードを書く前に/)).to contain_exactly(include("CLAUDE.md", "リンクされた", "決まりを読む"))
    end
  end

  requirement "start-worker は、仕事のコードの作業者に、コアのコードで報告して止まる決まりを付ける" do
    it "push の before が無いリポジトリに限って止め、連絡する場面にも入れる" do
      rules = start_worker("--frame").stdout
      stop = rules.lines.grep(/残りとテストを書く前/)
      expect(stop).to contain_exactly(include("push の before が無い", "リードに報告して止まる"))
      expect(rules).to include("- コアのコードができた報告（仕事のコードだけ）")
    end
  end

  def pace(five:, seven: [0, 50], cxgo: {})
    window = ->(pair) { pair && { "used" => pair[0], "elapsed" => pair[1] } }
    set_world
    sandbox.write(".sandbox-home/.claude/pace.json", { "claude" => { "5h" => window.(five), "7d" => window.(seven) }, "cxgo" => cxgo }.to_json)
  end

  def expect_agent(agent, *args)
    result = start_worker(*args, "repo")
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout.lines.last).to start_with("agent #{agent} (")
    expect(launch!["agent"]).to eq agent
    expect(hc_calls.map(&:last)).to include("agent=#{agent}")
    result.stdout.lines.last.chomp
  end

  requirement "start-worker は、`--claude` を付けたとき、使用量に関わらず claude で立てる" do
    it "枠を超えていても claude にする" do
      pace(five: [100, 0], seven: [100, 0])
      expect(expect_agent("claude", "--claude")).to eq "agent claude (--claude)"
    end
  end

  requirement "start-worker は、5時間と7日の枠の両方で使用量が経過した時間の割合以下のとき、claude で立てる" do
    it "使用量が経過と同じか少なく、残りが30%以上なら claude にする" do
      [{ five: [50, 50], seven: [10, 50] }, { five: [70, 90], seven: [10, 50] }].each do |windows|
        pace(**windows)
        expect_agent("claude")
      end
    end
  end

  requirement "start-worker は、どちらかの枠で使用量が経過した時間の割合を超えたとき、cxgo で立てる" do
    it "5h か 7d の片方が超えれば cxgo にし、経過を超えたことを理由に出す" do
      pace(five: [51, 50])
      expect(expect_agent("cxgo")).to eq "agent cxgo (claude の使用量が経過を超えた: 5h 使用51%/経過50%, 7d 使用0%/経過50%)"
      pace(five: [0, 40], seven: [61, 50])
      expect_agent("cxgo")
    end
  end

  requirement "start-worker は、5時間か7日の枠の残りが30%未満なら、使用量が経過より遅れていても cxgo で立てる" do
    it "残りが30%を切った枠の残りの割合も理由に出す" do
      pace(five: [71, 99], seven: [10, 50])
      expect(expect_agent("cxgo")).to eq "agent cxgo (claude の残りが 30% 未満: 5h 使用71%/経過99%/残り29%, 7d 使用10%/経過50%/残り90%)"
      pace(five: [10, 99], seven: [71, 99])
      expect(expect_agent("cxgo")).to eq "agent cxgo (claude の残りが 30% 未満: 5h 使用10%/経過99%/残り90%, 7d 使用71%/経過99%/残り29%)"
    end
  end

  requirement "start-worker は、1時間以内の cxgo の使用量が 98% 以上なら、claude の枠に関わらず claude で立てる" do
    it "claude が超えていても読めなくても claude にする" do
      [{ five: [90, 0], cxgo: { "5h" => 98 } }, { five: nil, cxgo: { "5h" => 0, "7d" => 99 } }].each do |windows|
        pace(**windows)
        expect_agent("claude")
      end
    end
  end

  requirement "claude の使用量か枠の戻る時刻が読めず、cxgo の枠も残っているとき、start-worker は、cxgo で立て、読めなかった理由を1行で出す" do
    it "読めない枠の名前を理由に出す" do
      pace(five: nil, cxgo: { "5h" => 97 })
      expect(expect_agent("cxgo")).to eq "agent cxgo (claude の使用量か戻る時刻が読めない: 5h)"
    end

    it "statusline.rb が失敗したら、失敗の中身を理由に出す" do
      set_world
      sandbox.write(".sandbox-home/.claude/statusline.rb", "#!/bin/sh\necho boom >&2\nexit 1\n", executable: true)
      expect(expect_agent("cxgo")).to include("statusline.rb pace が失敗 (cxgo の枠も不明): boom")
    end
  end

  requirement "start-worker は、選んだ理由の行に、5時間と7日の枠の使用量と経過した時間の割合を書く" do
    it "使用と経過の割合を出す" do
      pace(five: [21, 40], seven: [29, 34])
      expect(expect_agent("claude")).to eq "agent claude (claude の使用量が経過以内: 5h 使用21%/経過40%, 7d 使用29%/経過34%)"
    end
  end

  requirement "start-worker は、確認で止まる・始まらない・終わると、端末を残し、送り直さず画面の終わりを出して失敗する" do
    it "3つの止まり方を、端末と画面の終わりを見せ、何も送らず閉じずに失敗する" do
      set_world(launched: { "status" => "blocked", "screen" => "Do you trust the files in this folder?\n❯ 1. Yes" })
      blocked = start_worker("repo")
      expect([blocked.exit_code, blocked.stderr]).to eq [1, "start-worker: t9 (p9) is blocked, maybe on a confirmation. Not answered, not closed, not sent again; whether the task arrived is unknown. End of its screen:\nDo you trust the files in this folder?\n❯ 1. Yes\n"]
      expect_left_running
      set_world(launched: { "status" => "idle", "screen" => "waiting" })
      slow = start_worker("repo", env: { "START_WORKER_WAIT_SECONDS" => "1" })
      expect([slow.exit_code, slow.stderr]).to eq [1, "start-worker: t9 (p9) did not start working within 1 seconds. Not answered, not closed, not sent again; whether the task arrived is unknown. End of its screen:\nwaiting\n"]
      expect_left_running
      set_world(launched: { "status" => nil, "state" => "exited", "screen" => "command not found: claude" })
      ended = start_worker("repo")
      expect([ended.exit_code, ended.stderr]).to eq [1, "start-worker: t9 (p9) ended right after it started. Not answered, not closed, not sent again; whether the task arrived is unknown. End of its screen:\ncommand not found: claude\n"]
      expect_left_running
    end
  end

  requirement "start-worker は、hc の操作が失敗したら、失敗した操作を出して失敗する" do
    it "hc get が失敗すると、何も立てずに失敗する" do
      set_world(broken: ["hc get"])
      result = start_worker("repo")
      expect([result.exit_code, result.stderr]).to eq [1, "start-worker: hc get failed\n"]
      expect(do_calls).to be_empty
    end

    it "止まった端末の画面を hc read で読めなくても、画面を空にして止まった理由を出す" do
      set_world(broken: ["hc read"], launched: { "status" => "blocked" })
      result = start_worker("repo")
      expect([result.exit_code, result.stderr]).to eq [1, "start-worker: t9 (p9) is blocked, maybe on a confirmation. Not answered, not closed, not sent again; whether the task arrived is unknown. End of its screen:\n"]
      expect_left_running
    end
  end

  requirement "start-worker は、名前付けが失敗したら、付いた物を出し、端末を残して失敗する" do
    it "片方だけの失敗は付いた方を出し、両方失敗ならそう出し、どれも端末を閉じずに失敗する" do
      cases = [
        [["herdr-app do pane.rename"], "named moss with hc label only (pane.rename failed)"],
        [["hc label"], "named moss with pane.rename only (hc label failed)"],
        [["herdr-app do pane.rename", "hc label"], "could not name moss (pane.rename and hc label both failed)"],
      ]
      cases.each do |broken, reason|
        set_world(broken:)
        result = start_worker("repo")
        expect([result.exit_code, result.stderr]).to eq [1, "start-worker: #{reason}. t9 (p9) is left running\n"]
        expect(do_calls.map { |call| call[2] }).to eq %w[tab.new pane.rename]
        expect(hc_calls).to eq [["hc", "label", "t9", "name=moss"]]
      end
    end
  end

  requirement "start-worker は、agent の札付けが失敗したら、端末を残して失敗する" do
    it "名前は付いたまま端末を残し、失敗した札を出して終わる" do
      set_world(broken: ["hc label agent"])
      result = start_worker("repo")
      expect([result.exit_code, result.stderr]).to eq [1, "start-worker: could not label t9 (p9) agent=cxgo. It is left running\n"]
      expect(do_calls.map { |call| call[2] }).to eq %w[tab.new pane.rename]
      expect(hc_calls).to eq [["hc", "label", "t9", "name=moss"], ["hc", "label", "t9", "lead=t1"], ["hc", "label", "t9", "agent=cxgo"]]
    end
  end

  requirement "start-worker は、herdr-app の一覧が null のとき、一覧が無いことと直し方を出し、端末を立てずに失敗する" do
    it "herdr-app を起動し直すように1行で出し、何も作らない" do
      set_world(broken: ["herdr-app ls"])
      result = start_worker("repo")
      expect([result.exit_code, result.stderr]).to eq [1, "start-worker: herdr-app ls has no spaces. Restart herdr-app and try again\n"]
      expect([do_calls, hc_calls]).to eq [[], []]
    end
  end

  requirement "start-worker は、立った端末のペインが herdr-app ls に無いとき、端末の番号を出し、端末を残して失敗する" do
    it "タブは作られたがペインが引けず、名前も付けず、端末を閉じずに失敗する" do
      set_world(broken: ["herdr-app ls pane"])
      result = start_worker("repo")
      expect([result.exit_code, result.stderr]).to eq [1, "start-worker: started t9, but its pane is not in herdr-app ls. t9 is left running\n"]
      expect(do_calls.map { |call| call[2] }).to eq ["tab.new"]
      expect(hc_calls).to be_empty
    end
  end

  requirement "start-worker は、herdr-app の命令が失敗したとき、失敗した命令と理由を出して失敗する" do
    it "タブを作る命令が失敗したら、命令と理由を出し、ほかの札は付けない" do
      set_world(broken: ["herdr-app do tab.new"])
      result = start_worker("repo")
      expect([result.exit_code, result.stderr]).to eq [1, "start-worker: herdr-app do tab.new failed: tab.new failed\n"]
      expect(do_calls.map { |call| call[2] }).to eq ["tab.new"]
      expect(hc_calls).to be_empty
    end
  end
  requirement "start-worker は、作業者が止まったらリードに知らせる設定と worktree の札を付ける" do
    def worker_hooks
      argv = launch!["argv"]
      JSON.parse(argv[argv.index("--settings") + 1]).fetch("hooks")
    end

    def stop_hook = worker_hooks.dig("Stop", 0, "hooks", 0)

    def stop(command) = sandbox.run(["sh", "-c", command], env: { "HC_TERMINAL_ID" => "t9" })

    it "起動の設定に Stop hook だけを渡し、その命令で立てたリードに届く" do
      expect(start_worker("repo").exit_code).to eq 0
      expect(worker_hooks.keys).to eq ["Stop"]
      expect(stop_hook["type"]).to eq "command"
      expect(stop(stop_hook["command"]).exit_code).to eq 0
      expect(calls.last).to eq ["hc", "send", "t1", "moss stopped"]
    end

    it "引き継ぎの手順のコマンドで送り先を替えると、同じ命令で新しいリードに届く" do
      expect(start_worker("repo").exit_code).to eq 0
      world = JSON.parse(sandbox.read("bin/world.json"))
      world["terminals"].reject! { it["address"] == "t1" }
      world["terminals"] << terminal("t5", "p5", tab: "lead", name: "nova")
      sandbox.write("bin/world.json", world.to_json)
      handoff = File.read(File.join(Sandbox::DOTFILES, "harness/skills/lead/handoff/SKILL.md"))
      command = handoff[/`(hc ls .*--label lead=.*)`/, 1].sub("<自分の番号>", "t1").sub("<新しいリードの番号>", "t5")
      expect(sandbox.run(["sh", "-c", command]).exit_code).to eq 0
      expect(stop(stop_hook["command"]).exit_code).to eq 0
      expect(calls.last).to eq ["hc", "send", "t5", "moss stopped"]
    end

    it "札を付ける前に失敗して残った作業者の知らせは、立てたリードに届く" do
      set_world(broken: ["hc label"])
      expect(start_worker("repo").exit_code).to eq 1
      expect(stop(stop_hook["command"]).exit_code).to eq 0
      expect(calls.last).to eq ["hc", "send", "t1", "moss stopped"]
    end

    it "--task を渡した時だけ task の札も付け、渡さない時は付けない" do
      with_task = start_worker("--task", "6-2", "repo")
      expect(with_task.exit_code).to eq(0), with_task.output
      expect(hc_calls.last(2).map { |call| call.drop(1) }).to eq [["label", "t9", "worktree=repo"], ["label", "t9", "task=6-2"]]
      set_world
      without_task = start_worker("repo")
      expect(without_task.exit_code).to eq(0), without_task.output
      expect(hc_calls.map { |call| call.last }).to eq %w[name=moss lead=t1 agent=cxgo worktree=repo]
    end
  end

  requirement "start-worker は、gate が開いているフォルダに作業者を立てると、作業者の端末の gate のラベルを実装中にする" do
    it "gate が開いた git のフォルダに立てると、作業者の端末に実装中を付ける" do
      sandbox.git_repository("repo")
      sandbox.write("repo/.git/gate.json", "{}")
      result = start_worker("repo")
      expect(result.exit_code).to eq(0), result.output
      expect(hc_calls.last).to eq ["hc", "label", "t9", "gate=実装中"]
      worker = JSON.parse(sandbox.read("bin/world.json"))["terminals"].find { it["address"] == "t9" }
      expect(worker["gate"]).to eq "実装中"
    end
  end

  requirement "start-worker は、gate が開いていないフォルダに作業者を立てると、gate のラベルを付けない" do
    it "gate の無い git のフォルダでも、git でないフォルダでも付けない" do
      sandbox.git_repository("repo")
      closed = start_worker("repo")
      expect(closed.exit_code).to eq(0), closed.output
      expect(hc_calls.map(&:last)).not_to include("gate=実装中")
      set_world
      outside = start_worker("worktrees/repo-b")
      expect(outside.exit_code).to eq(0), outside.output
      expect(hc_calls.map(&:last)).not_to include("gate=実装中")
    end
  end

  requirement "端末を調べられない時、start-worker は、ラベルを付けずに、ほかの仕事を続ける" do
    it "gate の札を付けられなくても、作業者を立てて終わる" do
      sandbox.git_repository("repo")
      sandbox.write("repo/.git/gate.json", "{}")
      set_world(broken: ["hc label gate"])
      result = start_worker("repo")
      expect(result.exit_code).to eq(0), result.output
      worker = JSON.parse(sandbox.read("bin/world.json"))["terminals"].find { it["address"] == "t9" }
      expect(worker["gate"]).to be_nil
      expect(worker.values_at("name", "lead", "agent", "worktree")).to eq %w[moss t1 cxgo repo]
    end
  end

  requirement "start-worker は、下位フォルダを渡すと、worktree の札にリポジトリの一番上の名前を付ける" do
    it "git の中のフォルダでは一番上の名前を付け、git の外ではフォルダ名を付ける" do
      sandbox.git_repository("repo")
      sandbox.folder("repo", "app")
      sandbox.write("repo/.git/gate.json", "{}")
      inside = start_worker("repo/app")
      expect(inside.exit_code).to eq(0), inside.output
      worker = JSON.parse(sandbox.read("bin/world.json"))["terminals"].find { it["address"] == "t9" }
      expect(worker.values_at("worktree", "gate")).to eq ["repo", "実装中"]
      set_world
      outside = start_worker("worktrees/repo-b")
      expect(outside.exit_code).to eq(0), outside.output
      worker = JSON.parse(sandbox.read("bin/world.json"))["terminals"].find { it["address"] == "t9" }
      expect(worker["worktree"]).to eq "repo-b"
    end
  end

  def dotfiles_and_others
    dotfiles = sandbox.git_repository(".sandbox-home", ".dotfiles")
    sandbox.git(dotfiles, "commit", "-q", "--allow-empty", "-m", "init")
    sandbox.git(dotfiles, "worktree", "add", "-q", sandbox.path("dotfiles-wt"))
    sandbox.git_repository("other")
  end

  def connection_flags(folder)
    set_world
    result = start_worker(folder)
    expect(result.exit_code).to eq(0), result.output
    launch!["argv"] & %w[--strict-mcp-config --no-chrome]
  end

  requirement "start-worker は、dotfiles のチェックアウトか worktree では、外部サービスと Chrome につながない引数を付ける" do
    it "チェックアウトと、その中のフォルダと、worktree で、両方の引数を付ける" do
      dotfiles_and_others
      sandbox.folder(".sandbox-home", ".dotfiles", "harness")
      [".sandbox-home/.dotfiles", ".sandbox-home/.dotfiles/harness", "dotfiles-wt"].each do |folder|
        expect(connection_flags(folder)).to eq(%w[--strict-mcp-config --no-chrome]), folder
      end
    end
  end

  requirement "start-worker は、dotfiles 以外のフォルダでは、外部サービスと Chrome につながない引数を付けない" do
    it "ほかのリポジトリと、git でないフォルダでは、どちらの引数も付けない" do
      dotfiles_and_others
      %w[other repo].each do |folder|
        expect(connection_flags(folder)).to eq([]), folder
      end
    end
  end

  requirement "start-worker は、dotfiles のリードが引き継ぐ手順にも、同じ接続なしの引数を足させる" do
    it "引き継ぎの手順が、どの起動の命令にも両方の引数を足すように書いている" do
      handoff = File.read(File.join(Sandbox::DOTFILES, "harness/skills/lead/handoff/SKILL.md"))
      section = handoff[/^## リードが新しいリードを立てるとき$(.*?)^## /m, 1]
      expect(section.lines.grep(/dotfiles のリード/)).to contain_exactly(include("どの起動の命令にも", "`--strict-mcp-config --no-chrome` を足す"))
    end
  end

end
