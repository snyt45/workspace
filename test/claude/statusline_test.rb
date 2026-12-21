require "minitest/autorun"
require_relative "../support/statusline_sandbox"

describe "statusline" do
  let(:sandbox) { StatuslineSandbox.new }
  after { sandbox.cleanup }

  it "JSON からモデルと各欄を「名前 棒 N%」で並べ、渡されない欄は出さない（幅が取れなければ 1 段・棒10）" do
    expected = " Opus 5.5 \e[2m│\e[0m ctx \e[38;2;63;200;80m█▎░░░░░░░░ 12%\e[0m " \
               "\e[2m│\e[0m 5h \e[38;2;255;150;60m██████▎░░░ 62%\e[0m " \
               "\e[2m│\e[0m cpu \e[38;2;102;200;80m██░░░░░░░░ 20%\e[0m " \
               "\e[2m│\e[0m mem \e[38;2;255;200;60m█████░░░░░ 50%\e[0m " \
               "\e[2m│\e[0m disk \e[38;2;255;120;60m███████░░░ 70%\e[0m "

    assert_equal expected, sandbox.line(ctx: 12.5, five_hour: 62.5)
  end

  # [段数, 1 段目の棒のマス数, cpu の棒のマス数]。0 は棒なし。ctx 12.5%・5h 62.5% のときの、各形が入る最小の幅
  SHAPES = [[115, [1, 10, 10]], [90, [1, 5, 5]], [72, [1, 5, 0]], [60, [1, 0, 0]], [48, [2, 5, 5]], [0, [2, 0, 0]]].freeze

  def shape(out)
    bar = ->(label) { out.gsub(/\e\[[0-9;]*m/, "")[/#{label} ([█▏▎▍▌▋▊▉░]+)/, 1].to_s.size }
    [out.count("\n") + 1, bar["ctx"], bar["cpu"]]
  end

  it "端末の幅に入る最初の形（棒10・棒5・cpu 等は数字だけ・全部数字だけ・2段・2段で数字だけ）を選ぶ" do
    SHAPES.each_with_index do |(width, expected), i|
      assert_equal expected, shape(sandbox.line(ctx: 12.5, five_hour: 62.5, cols: [width, 20].max)), "幅 #{width}"
      next if i.zero?

      wider = SHAPES[i - 1]
      assert_equal wider.last, shape(sandbox.line(ctx: 12.5, five_hour: 62.5, cols: wider.first)), "幅 #{wider.first}"
      assert_equal expected, shape(sandbox.line(ctx: 12.5, five_hour: 62.5, cols: wider.first - 1)), "幅 #{wider.first - 1}"
    end
  end

  describe "自分の端末のラベル（Agents のカードが読む）" do
    it "今のラベルと違う物だけ、agent.model と agent.effort を hc label で付ける" do
      sandbox.line(cols: 140, effort: "high")
      assert_equal [["label", "T1", "agent.model=Opus 5.5", "agent.effort=high"]], sandbox.label_calls
    end

    it "今のラベルと同じなら付けず、片方だけ違えばその1つだけ付ける" do
      same = { "agent.model" => "Opus 5.5", "agent.effort" => "high" }
      sandbox.line(cols: 140, effort: "high", labels: same)
      assert_empty sandbox.label_calls(wait: 0.5)

      sandbox.line(cols: 140, effort: "medium", labels: same)
      assert_equal [["label", "T1", "agent.effort=medium"]], sandbox.label_calls
    end

    it "effort が渡らないときは agent.effort を付けず、前の値が残っていれば消す" do
      sandbox.line(cols: 140, labels: { "agent.model" => "Opus 5.5" })
      assert_empty sandbox.label_calls(wait: 0.5)

      sandbox.line(cols: 140, labels: { "agent.model" => "Opus 5.5", "agent.effort" => "high" })
      assert_equal [["label", "T1", "agent.effort="]], sandbox.label_calls
    end

    it "hc label が失敗しても、遅くても、ステータス行は同じ表示を待たずに出す" do
      plain = sandbox.line(cols: 140, ctx: 12.5)
      failing = sandbox.line(cols: 140, ctx: 12.5, effort: "high", on_label: %(exit 1 if ARGV.first == "label"))
      started = Time.now
      slow = sandbox.line(cols: 140, ctx: 12.5, effort: "high", on_label: %(sleep 5 if ARGV.first == "label"))

      assert_equal plain, failing
      assert_equal plain, slow
      assert_operator Time.now - started, :<, 3
    end

    it "herdr の外では hc を呼ばない" do
      sandbox.line(effort: "high")
      assert_empty sandbox.calls("hc")
    end
  end

  it "幅が取れないときは先頭の形（1 段・棒10）を使う" do
    assert_equal [1, 10, 10], shape(sandbox.line(ctx: 12.5, five_hour: 62.5))
  end

  it "モデルの名前が無ければ Claude と出す" do
    assert_match(/\A Claude \e\[2m│\e\[0m cpu /, sandbox.line(model: "Claude"))
  end

  it "cpu・mem・disk は取った値を数秒キャッシュし、古くなったら取り直す" do
    2.times { sandbox.line }
    assert_equal 1, sandbox.calls("ps").size

    sandbox.make_cache_stale
    sandbox.line
    assert_equal 2, sandbox.calls("ps").size
  end

  it "取れなかった欄は出さない" do
    sandbox.fake_system_commands
    sandbox.fake_command("df", exit_code: 1)
    out = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, input: "{}", env: { "TMPDIR" => sandbox.folder("tmp") }).stdout

    assert_equal [true, false], [out.include?("mem"), out.include?("disk")]
  end

  it "usage は画面のステータス行から 5h と 7d を読む" do
    result = sandbox.usage(sandbox.screen_line(ctx: 20, five_hour: 47, seven_day: 56))

    assert_equal "5h 47% 7d 56%\n", result.stdout
  end

  it "usage は 2 段の画面でも、2 段目（cpu・mem・disk）に惑わされず 1 段目から読む" do
    first, second = sandbox.line(ctx: 20, five_hour: 47, seven_day: 56, cols: 40).gsub(/\e\[[0-9;]*m/, "").split("\n")

    assert_equal "5h 47% 7d 56%\n", sandbox.usage(first, second).stdout
  end

  it "usage は 0% の欄も読み、無い欄は 0% と読む" do
    assert_equal "5h 0% 7d 0%\n", sandbox.usage(sandbox.screen_line(five_hour: 0, seven_day: 0)).stdout
    assert_equal "5h 0% 7d 31%\n", sandbox.usage(sandbox.screen_line(ctx: 22, seven_day: 31)).stdout
  end

  describe "画面の端でステータス行が切れているとき" do
    let(:whole) { sandbox.screen_line(ctx: 20, five_hour: 47, seven_day: 93) }

    def cut_after(text) = "#{whole[/\A.*?#{Regexp.escape(text)}/]}…"
    def unreadable(shown) = [1, "", "statusline: the status line is cut off on the screen: #{shown}\n"]
    def read(*lines) = sandbox.usage(*lines).then { [it.exit_code, it.stdout, it.stderr] }

    it "usage は、切れて読めない欄を 0% とせず ? と書いた理由を出し、標準出力は空のまま 1 で終わる" do
      assert_equal unreadable("5h 47% 7d ?"), read(cut_after("▎ 9"))
      assert_equal unreadable("5h 47% 7d ?"), read(cut_after("│ 7d █"))
      assert_equal unreadable("5h 47% 7d ?"), read(cut_after("47% │ 7"))
      assert_equal unreadable("5h 47% 7d ?"), read(cut_after("47% "))
      assert_equal unreadable("5h ? 7d ?"), read(cut_after("░ 4"))
    end

    it "usage は、切れた行より上にある古いステータス行を読まない" do
      assert_equal unreadable("5h ? 7d ?"), read(sandbox.screen_line(five_hour: 10, seven_day: 10), cut_after("░ 4"))
    end

    it "usage は、5h と 7d より後ろで切れていれば、読めた値と、無い欄の 0% を出す" do
      assert_equal "5h 47% 7d 93%\n", sandbox.usage(cut_after("93%")).stdout
      without_seven_day = sandbox.screen_line(five_hour: 47)[/\A.*cpu █/]
      assert_equal "5h 47% 7d 0%\n", sandbox.usage("#{without_seven_day}…").stdout
    end
  end

  it "usage は画面のいちばん下のステータス行を使う" do
    older = sandbox.screen_line(five_hour: 10, seven_day: 10)
    newer = sandbox.screen_line(five_hour: 12, seven_day: 30)

    assert_equal "5h 12% 7d 30%\n", sandbox.usage(older, "output", newer).stdout
  end

  it "usage は 5h も 7d も無い画面と、hc の失敗を、道具の名前つきの文で 1 で終わる" do
    no_line = sandbox.usage(sandbox.screen_line(ctx: 20), "output")
    hc_failed = sandbox.usage_when_hc_fails

    assert_equal [1, "statusline: no status line with a 5h or 7d field on the screen\n"], [no_line.exit_code, no_line.stderr]
    assert_equal 1, hc_failed.exit_code
    assert_match(/\Astatusline: hc read T1 failed/, hc_failed.stderr)
  end

  describe "契約ごとの使用量" do
    GO_BODY = { "rolling" => { "percent" => 31 }, "weekly" => { "percent" => 64 } }.to_json

    def go_line(**) = sandbox.line(contract: :go, **).gsub(/\e\[[0-9;]*m/, "")

    it "OpenCode Go では、rate_limits が渡らなくても API の rolling を 5h、weekly を 7d として同じ形で出す" do
      sandbox.fake_go_usage(GO_BODY)

      assert_includes go_line(ctx: 12.5), "│ 5h ███░░░░░░░ 31% │ 7d ██████▍░░░ 64% │ cpu"
      assert_includes go_line(ctx: 12.5), "ctx █▎░░░░░░░░ 12% │ 5h"
    end

    it "Go のトークンは curl の引数に出さず標準入力で渡し、使用量は数秒キャッシュして古くなれば取り直す" do
      sandbox.fake_go_usage(GO_BODY)
      2.times { go_line }

      assert_equal 1, sandbox.calls("curl").size
      assert_equal [], sandbox.calls("curl").flatten.grep(/go-fake-token/)
      assert_includes sandbox.curl_stdin, "Authorization: Bearer go-fake-token"

      File.utime(Time.now - 60, Time.now - 60, sandbox.path("tmp/statusline-go-usage.json"))
      go_line
      assert_equal 2, sandbox.calls("curl").size
    end

    it "Go の使用量が取れない時（API の失敗・読めない答え）は 5h と 7d を出さず、ほかの欄は出す" do
      sandbox.fake_go_usage("", exit_code: 22)
      failed = go_line(ctx: 12.5)
      garbled = ["not json", "null", "42", { "rolling" => 5 }.to_json, { "rolling" => { "percent" => {} } }.to_json, { "rolling" => { "percent" => "abc" } }.to_json].map do |body|
        sandbox.fake_go_usage(body)
        File.delete(sandbox.path("tmp/statusline-go-usage.json")) if File.exist?(sandbox.path("tmp/statusline-go-usage.json"))
        go_line(ctx: 12.5)
      end

      [failed, *garbled].each do |out|
        assert_includes out, "ctx"
        assert_includes out, "cpu"
        refute_match(/5h|7d/, out)
      end
    end

    it "失敗した取得はキャッシュせず、次の呼び出しで取り直す" do
      sandbox.fake_go_usage("", exit_code: 22)
      2.times { go_line }

      assert_equal 2, sandbox.calls("curl").size
    end

    it "Go のトークンが無い（空の）ときは API を呼ばず、5h と 7d を出さない" do
      sandbox.fake_go_usage(GO_BODY)
      sandbox.fake_system_commands
      env = sandbox.contract_env(:go).merge("ANTHROPIC_AUTH_TOKEN" => "", "TMPDIR" => sandbox.folder("tmp"))
      out = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, input: "{}", env:).stdout

      assert_empty sandbox.calls("curl")
      refute_match(/5h|7d/, out)

      env["ANTHROPIC_AUTH_TOKEN"] = %(bad"token\nheader = "X: y)
      sandbox.run_ruby(StatuslineSandbox::STATUSLINE, input: "{}", env:)
      assert_empty sandbox.calls("curl")
    end

    it "Anthropic API キーの環境では 5h と 7d を出さず、usage は上限が無い理由を出して 1 で終わる" do
      out = sandbox.line(contract: :api, ctx: 12.5, five_hour: 62.5).gsub(/\e\[[0-9;]*m/, "")
      result = sandbox.usage(sandbox.screen_line(ctx: 20), contract: :api)

      refute_match(/5h|7d/, out)
      assert_equal [1, ""], [result.exit_code, result.stdout]
      assert_match(/\Astatusline: an Anthropic API key has no 5h or 7d limit/, result.stderr)
    end

    it "ANTHROPIC_BASE_URL が OpenCode Go なら、API キーがあっても Go を使う" do
      sandbox.fake_go_usage(GO_BODY)
      env = sandbox.contract_env(:go).merge("ANTHROPIC_API_KEY" => "sk-fake", "TMPDIR" => sandbox.folder("tmp"))
      sandbox.fake_system_commands
      out = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, input: "{}", env:).stdout

      assert_includes out, "31%"
    end

    it "usage は、Go の使用量が読めない時（応答の形が違う・トークンが空）は理由を出して 1 で終わる" do
      sandbox.fake_go_usage("null")
      result = sandbox.usage(sandbox.screen_line(five_hour: 31, seven_day: 64), contract: :go)

      assert_equal [1, ""], [result.exit_code, result.stdout]
      assert_match(/\Astatusline: could not read the OpenCode Go usage/, result.stderr)
    end

    it "usage は Go でも画面の 5h と 7d を同じ形で読む" do
      sandbox.fake_go_usage(GO_BODY)
      assert_equal "5h 31% 7d 64%\n", sandbox.usage(sandbox.screen_line(five_hour: 31, seven_day: 64), contract: :go).stdout
    end
  end

  it "--help で使い方を出し、知らない引数は道具の名前つきの文で 1 で終わる" do
    help = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "--help")
    wrong = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "nope")

    assert_equal [0, true], [help.exit_code, help.stdout.include?("usage: statusline.rb")]
    assert_equal [1, "statusline: usage: statusline.rb [usage [<terminal>]]\n"], [wrong.exit_code, wrong.stderr]
  end
end
