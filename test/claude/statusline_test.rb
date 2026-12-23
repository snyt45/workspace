require "minitest/autorun"
require_relative "../support/statusline_sandbox"

describe "statusline" do
  let(:sandbox) { StatuslineSandbox.new }
  after { sandbox.cleanup }

  def assistant(usage, id: "msg_1")
    { "type" => "assistant", "message" => { "id" => id, "usage" => usage } }
  end

  def token_usage(input: 0, cache_creation: 0, cache_read: 0, output: 0)
    { "input_tokens" => input, "cache_creation_input_tokens" => cache_creation,
      "cache_read_input_tokens" => cache_read, "output_tokens" => output }
  end

  def transcript(entries, name: "transcript.jsonl") = sandbox.write_transcript(entries, name:)

  def plain(text) = text.gsub(/\e\[[0-9;]*m/, "")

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

  describe "pace（start-worker が読む使用量）" do
    let(:tmp) { sandbox.folder("tmp") }

    def run_statusline(*args, input: nil, env: {})
      env = sandbox.contract_env(:subscription).merge("TMPDIR" => tmp, "HC_TERMINAL_ID" => nil).merge(env)
      sandbox.run_ruby(StatuslineSandbox::STATUSLINE, *args, input:, env:).stdout
    end

    def render(five, resets_at, env: {})
      window = { "used_percentage" => five, "resets_at" => resets_at }.compact
      run_statusline(input: JSON.generate("rate_limits" => { "five_hour" => window }), env:)
    end

    def pace = JSON.parse(run_statusline("pace"))

    it "claude の会話で描いた最後の値と経過の割合を出し、cxgo の会話や古い値では上書きしない" do
      resets_at = Time.now.to_i + 9000
      render(30, resets_at)
      render(10, resets_at)
      render(80, resets_at, env: { "ANTHROPIC_BASE_URL" => "https://opencode.ai/zen/go" })

      assert_equal 30, pace.dig("claude", "5h", "used")
      assert_in_delta 50, pace.dig("claude", "5h", "elapsed"), 1
      assert_nil pace.dig("claude", "7d")
    end

    it "戻る時刻を過ぎた値は使用量0、戻る時刻が無い値は読めない" do
      render(90, Time.now.to_i - 1)
      assert_equal 0, pace.dig("claude", "5h", "used")

      File.delete(File.join(tmp, "statusline-claude-limits.json"))
      render(90, nil)
      assert_nil pace.dig("claude", "5h")
    end

    it "cxgo の使用量は、1時間以内に残った値だけを出す" do
      file = File.join(tmp, "statusline-go-usage.json")
      File.write(file, '{"5h":2.0}')
      assert_equal({ "5h" => 2.0 }, pace["cxgo"])

      File.utime(Time.now - 3601, Time.now - 3601, file)
      assert_equal({}, pace["cxgo"])
    end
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
    GO_BODY = {
      "usage" => {
        "rolling" => { "status" => "ok", "percent" => 31, "resetsAt" => "2026-12-22T03:10:11.000Z" },
        "weekly" => { "status" => "ok", "percent" => 64, "resetsAt" => "2026-12-28T00:00:00.000Z" },
        "monthly" => { "status" => "ok", "percent" => 12, "resetsAt" => "2027-01-21T07:49:18.000Z" }
      }
    }.to_json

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
      garbled = ["not json", "null", "42", { "usage" => 5 }.to_json, { "usage" => { "rolling" => 5 } }.to_json, { "usage" => { "rolling" => { "percent" => {} } } }.to_json, { "usage" => { "rolling" => { "percent" => "abc" } } }.to_json].map do |body|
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

  it "使用量とキャッシュの当たりを、disk の後ろに棒なしの tok 欄で出し、契約では分けない" do
    fields = token_usage(input: 100_000, cache_read: 1_100_000, output: 34_567)
    path = transcript([
      { "type" => "user", "message" => { "usage" => token_usage(input: 9_999_999) } },
      assistant(fields, id: "msg_same"),
      assistant(fields, id: "msg_same"),
      { "type" => "assistant", "message" => { "id" => "msg_no_usage" } },
      assistant({}, id: "msg_empty_usage")
    ])
    out = sandbox.line(ctx: 12.5, five_hour: 62.5, transcript: path)
    tok = plain(out).split("│").last.strip

    assert_equal "tok 1.2M 92%", tok
    refute_match(/[█▏▎▍▌▋▊▉░]/, tok)
    assert_match(/\e\[2m│\e\[0m tok 1\.2M 92% \z/, out)

    sandbox.fake_go_usage({ "usage" => { "rolling" => { "percent" => 31 }, "weekly" => { "percent" => 64 } } }.to_json)
    [:subscription, :api, :go].each do |contract|
      assert_includes plain(sandbox.line(contract:, ctx: 12.5, transcript: path)), "│ tok 1.2M 92% ", contract.to_s
    end
  end

  it "量の単位は元の量で決め、1,000 未満はそのまま、1,000 以上は k、1,000,000 以上は M で小数1桁に四捨五入する" do
    { 999 => "999", 1_000 => "1.0k", 12_345 => "12.3k", 1_000_000 => "1.0M", 1_250_000 => "1.3M" }.each do |amount, shown|
      path = transcript([assistant(token_usage(input: amount), id: "msg_#{amount}")], name: "t#{amount}.jsonl")
      assert_includes plain(sandbox.line(ctx: 12.5, transcript: path)), "│ tok #{shown} 0% ", amount.to_s
    end

    boundary = transcript([assistant(token_usage(input: 999_950), id: "msg_boundary")], name: "boundary.jsonl")
    assert_includes plain(sandbox.line(ctx: 12.5, transcript: boundary)), "│ tok 1000.0k 0% "
  end

  it "キャッシュの割合は100倍して整数に四捨五入し、分母が 0 なら 0% にする" do
    two_thirds = transcript([assistant(token_usage(cache_creation: 1, cache_read: 2, output: 1), id: "two_thirds")], name: "two_thirds.jsonl")
    zero_input = transcript([assistant(token_usage(output: 5), id: "zero_input")], name: "zero_input.jsonl")
    all_cache = transcript([assistant(token_usage(input: 1, cache_read: 99), id: "all_cache")], name: "all_cache.jsonl")
    half = transcript([assistant(token_usage(input: 7, cache_read: 1), id: "half")], name: "half.jsonl")

    assert_includes plain(sandbox.line(ctx: 12.5, transcript: two_thirds)), "│ tok 4 67% "
    assert_includes plain(sandbox.line(ctx: 12.5, transcript: zero_input)), "│ tok 5 0% "
    assert_includes plain(sandbox.line(ctx: 12.5, transcript: all_cache)), "│ tok 100 99% "
    assert_includes plain(sandbox.line(ctx: 12.5, transcript: half)), "│ tok 8 13% "
  end

  it "記録が無い・読めない・usage が1つも無い時は tok を出さず、ほかの欄はそのまま出す" do
    expected = sandbox.line(ctx: 12.5, five_hour: 62.5)
    no_usage = transcript([
      { "type" => "user", "message" => { "usage" => token_usage(input: 100) } },
      { "type" => "assistant", "message" => { "id" => "msg_missing" } },
      assistant({}, id: "msg_empty")
    ], name: "no_usage.jsonl")
    paths = [
      sandbox.path("nowhere.jsonl"),
      transcript(["not json"], name: "broken.jsonl"),
      no_usage,
      transcript([], name: "empty.jsonl"),
      sandbox.folder("a_folder"),
      123,
      transcript([%({"type":"assistant","message":{"id":"msg_overflow","usage":{"input_tokens":1e400}}})], name: "overflow.jsonl")
    ]

    paths.each { assert_equal expected, sandbox.line(ctx: 12.5, five_hour: 62.5, transcript: it), it }
    assert_equal expected, sandbox.line(ctx: 12.5, five_hour: 62.5, transcript: "")
  end

  it "ステータス行は stdin の transcript_path を session_id の一時ファイルに残し、tokens は引数なしでそれを読む" do
    path = transcript([assistant(token_usage(input: 100_000, cache_read: 1_100_000, output: 34_567))])
    sandbox.line(transcript: path, session_id: "session-A")
    state = sandbox.path("tmp", "statusline-transcript-session-A")

    assert_equal path, File.read(state)

    result = sandbox.tokens(env: { "CLAUDE_CODE_SESSION_ID" => "session-A" })
    assert_equal [0, "tokens 1234567 cache 92%\n", ""], [result.exit_code, result.stdout, result.stderr]
  end

  it "親の違う起動（sh の子）からも、tokens は CLAUDE_CODE_SESSION_ID の一時ファイルを読める" do
    path = transcript([assistant(token_usage(input: 100_000, cache_read: 1_100_000, output: 34_567))])
    sandbox.line(transcript: path, session_id: "session-A")

    result = sandbox.tokens_via_shell(env: { "CLAUDE_CODE_SESSION_ID" => "session-A" })
    assert_equal [0, "tokens 1234567 cache 92%\n"], [result.exit_code, result.stdout]
  end

  it "一時ファイルに書けない session_id でも、ほかの欄と tok はそのまま出す" do
    path = transcript([assistant(token_usage(input: 100_000, cache_read: 1_100_000, output: 34_567))])
    expected = plain(sandbox.line(ctx: 12.5, five_hour: 62.5, transcript: path))
    out = plain(sandbox.line(ctx: 12.5, five_hour: 62.5, transcript: path, session_id: "no_such_folder/session"))

    assert_equal expected, out
    assert_includes out, "tok 1.2M 92%"
  end

  it "2段の形でも、tok は disk の後（2段目の最後）に出る" do
    path = transcript([assistant(token_usage(input: 100_000, cache_read: 1_100_000, output: 34_567))])
    lines = plain(sandbox.line(cols: 60, ctx: 12.5, five_hour: 62.5, transcript: path)).split("\n")

    assert_equal 2, lines.size
    refute_includes lines.first, "tok"
    assert_match(/│ disk [^│]+ │ tok 1\.2M 92% \z/, lines.last)
  end

  it "tokens は空の状態ファイルと読めない状態ファイルに、それぞれ理由を出して 1 で終わる" do
    empty_state = sandbox.write("tmp/statusline-transcript-session-empty", "\n")
    empty = sandbox.tokens(env: { "CLAUDE_CODE_SESSION_ID" => "session-empty" })
    assert_equal [1, ""], [empty.exit_code, empty.stdout]
    assert_equal "statusline: no transcript path recorded for this session: #{empty_state}\n", empty.stderr

    unreadable_state = sandbox.write("tmp/statusline-transcript-session-locked", "/tmp/some.jsonl\n")
    File.chmod(0o000, unreadable_state)
    begin
      locked = sandbox.tokens(env: { "CLAUDE_CODE_SESSION_ID" => "session-locked" })
    ensure
      File.chmod(0o600, unreadable_state)
    end
    assert_equal [1, ""], [locked.exit_code, locked.stdout]
    assert_match(/\Astatusline: cannot read recorded transcript: #{Regexp.escape(unreadable_state)} /, locked.stderr)

    bad_state = sandbox.write("tmp/statusline-transcript-session-bad", "\xFF\n".b)
    bad = sandbox.tokens(env: { "CLAUDE_CODE_SESSION_ID" => "session-bad" })
    assert_equal [1, ""], [bad.exit_code, bad.stdout]
    assert_match(/\Astatusline: cannot read recorded transcript: #{Regexp.escape(bad_state)} \(invalid byte sequence in UTF-8\)/, bad.stderr)
  end

  it "transcript_path か session_id が無い時は一時ファイルへ書かない" do
    path = transcript([assistant(token_usage(input: 100))], name: "no_state.jsonl")

    sandbox.line(transcript: path)
    sandbox.line(session_id: "session-B")
    sandbox.line(transcript: path, session_id: "")
    sandbox.line(transcript: "", session_id: "session-emptypath")

    assert_empty Dir[sandbox.path("tmp", "statusline-transcript-*")]
  end

  it "tokens <transcript> は量を丸めず、usage の無い欄は 0 と数え、同じ message.id は1回だけ数える" do
    first = token_usage(input: 3_000, cache_creation: 500, cache_read: 7_000, output: 1_500)
    second = { "input_tokens" => 200, "cache_read_input_tokens" => 300, "output_tokens" => 100 }
    no_id = { "type" => "assistant", "message" => { "usage" => token_usage(output: 40) } }
    path = transcript([
      "",
      "[]",
      assistant(first, id: "msg_a"),
      assistant(first, id: "msg_a"),
      assistant(second, id: "msg_b"),
      no_id,
      { "type" => "assistant", "message" => [] },
      { "type" => "assistant", "message" => { "id" => "msg_bad_fields", "usage" => [] } },
      { "type" => "user", "message" => { "usage" => token_usage(input: 999_999) } }
    ])
    result = sandbox.tokens(path)

    assert_equal [0, "tokens 12640 cache 66%\n", ""], [result.exit_code, result.stdout, result.stderr]
  end

  it "tokens は読めない記録・usage の無い記録・鍵の無い呼び出しに、理由を出して 1 で終わる" do
    missing_path = sandbox.path("nowhere.jsonl")
    missing = sandbox.tokens(missing_path)
    assert_equal [1, "", "statusline: no transcript file: #{missing_path}\n"], [missing.exit_code, missing.stdout, missing.stderr]

    broken_path = transcript(["not json"], name: "broken.jsonl")
    broken = sandbox.tokens(broken_path)
    assert_equal [1, ""], [broken.exit_code, broken.stdout]
    assert_match(/\Astatusline: cannot read transcript #{Regexp.escape(broken_path)}: /, broken.stderr)

    no_usage_path = transcript([{ "type" => "user", "message" => {} }, assistant({}, id: "empty")], name: "no_usage.jsonl")
    no_usage = sandbox.tokens(no_usage_path)
    assert_equal [1, "", "statusline: no usage in transcript: #{no_usage_path}\n"], [no_usage.exit_code, no_usage.stdout, no_usage.stderr]

    no_env = sandbox.tokens
    assert_equal [1, ""], [no_env.exit_code, no_env.stdout]
    assert_match(/\Astatusline: CLAUDE_CODE_SESSION_ID is not set/, no_env.stderr)

    no_state = sandbox.tokens(env: { "CLAUDE_CODE_SESSION_ID" => "session-none" })
    assert_equal [1, ""], [no_state.exit_code, no_state.stdout]
    assert_match(/\Astatusline: no recorded transcript for this session: /, no_state.stderr)

    invalid_path = sandbox.write("invalid_utf8.jsonl", "\xFF\n".b)
    invalid = sandbox.tokens(invalid_path)
    assert_equal [1, ""], [invalid.exit_code, invalid.stdout]
    assert_match(/\Astatusline: cannot read transcript #{Regexp.escape(invalid_path)}: invalid byte sequence in UTF-8/, invalid.stderr)

    locked_path = transcript([assistant(token_usage(input: 1))], name: "locked.jsonl")
    File.chmod(0o000, locked_path)
    begin
      locked = sandbox.tokens(locked_path)
    ensure
      File.chmod(0o600, locked_path)
    end
    assert_equal [1, ""], [locked.exit_code, locked.stdout]
    assert_match(/\Astatusline: cannot read transcript #{Regexp.escape(locked_path)}: /, locked.stderr)

    overflow_path = transcript([%({"type":"assistant","message":{"id":"msg_overflow","usage":{"input_tokens":1e400}}})], name: "overflow_tokens.jsonl")
    overflow = sandbox.tokens(overflow_path)
    assert_equal [1, "", "statusline: cannot read transcript #{overflow_path}: Infinity\n"], [overflow.exit_code, overflow.stdout, overflow.stderr]
  end

  it "tok の欄があっても、usage は 5h と 7d を同じに読み、画面の端で切れた判定も同じに働く" do
    path = transcript([assistant(token_usage(input: 100_000, cache_read: 1_100_000, output: 34_567))])
    whole = sandbox.screen_line(ctx: 20, five_hour: 47, seven_day: 56, transcript: path)
    assert_includes whole, "tok 1.2M 92%"
    assert_equal "5h 47% 7d 56%\n", sandbox.usage(whole).stdout

    cut = ->(at) { "#{whole[/\A.*?#{Regexp.escape(at)}/]}…" }
    inside_tok = sandbox.usage(cut.("tok 1.2M 9"))
    assert_equal [0, "5h 47% 7d 56%\n"], [inside_tok.exit_code, inside_tok.stdout]

    before_seven_day = sandbox.usage(cut.("47% "))
    assert_equal [1, "statusline: the status line is cut off on the screen: 5h 47% 7d ?\n"],
                 [before_seven_day.exit_code, before_seven_day.stderr]

    without_seven_day = sandbox.screen_line(five_hour: 47, transcript: path)
    assert_equal "5h 47% 7d 0%\n", sandbox.usage(without_seven_day).stdout

    assert_equal "5h 47% 7d 0%\n", sandbox.usage(" Opus 5.5 │ 5h 47% │ tok 1.2M 92…").stdout
  end

  it "最後の返事の入力トークンが 20 万を超えた時だけ、ステータス行のモデルの後ろに欄が足され、context は over と出す（積み上げや出力では超えない）" do
    seen = [200_000, 200_001].map do |size|
      path = transcript([
        assistant(token_usage(input: 150_000), id: "earlier"),
        assistant(token_usage(input: 1, cache_creation: 2, cache_read: size - 3, output: 9_000), id: "last"),
        assistant(token_usage, id: "api_error")
      ], name: "context#{size}.jsonl")
      after_model = plain(sandbox.line(ctx: 12.5, transcript: path, session_id: "s#{size}")).split("│")[1].strip
      env = sandbox.tokens_env("CLAUDE_CODE_SESSION_ID" => "s#{size}")
      given, recorded = [[path], []].map { |args| sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "context", *args, env:).stdout.split }
      assert_equal given, recorded
      [given[1].to_i, given[2], after_model.start_with?("ctx")]
    end

    assert_equal [[200_000, "within", true], [200_001, "over", false]], seen
  end

  def prompt(content = "次を頼む", **extra) = { "type" => "user", "message" => { "content" => content } }.merge(extra.transform_keys(&:to_s))

  def reply_tokens(path) = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "reply-tokens", input: JSON.generate("transcript_path" => path), env: sandbox.tokens_env)

  it "reply-tokens はユーザーの最後の発言より後を今回の返事として、合計と並べて systemMessage で出す（道具の結果・差し戻し・通知・要約は区切りにしない）" do
    call = ->(id, output) { assistant(token_usage(input: 100, cache_read: 900, output:), id:) }
    path = transcript([
      prompt, assistant(token_usage(input: 1_000, output: 5_000), id: "earlier"),
      prompt([{ "type" => "text", "text" => "今回" }], origin: { "kind" => "human" }), call.("a", 1_000),
      prompt([{ "type" => "tool_result", "content" => "ok" }]), call.("b", 500), call.("b", 500),
      prompt("Stop hook feedback:", isMeta: true), call.("c", 500),
      prompt("done", origin: { "kind" => "task-notification" }),
      prompt("summary", isCompactSummary: true),
      prompt("sub", isSidechain: true)
    ])
    result = reply_tokens(path)

    assert_equal [0, ""], [result.exit_code, result.stderr]
    assert_equal({ "systemMessage" => "tokens: this reply 5.0k (90% cached) · total 11.0k (68% cached)" }, JSON.parse(result.stdout))
  end

  it "reply-tokens は作業中に届いたユーザーの発言も区切りにし、作業中に届いた通知は区切りにしない" do
    queued = ->(kind) { { "type" => "attachment", "attachment" => { "type" => "queued_command", "prompt" => "次", "origin" => { "kind" => kind } } } }
    call = ->(id) { assistant(token_usage(output: 1_000), id:) }
    result = reply_tokens(transcript([prompt, call.("a"), queued.("human"), call.("b"), queued.("task-notification"), call.("c")]))

    assert_includes result.stdout, "this reply 2.0k "
    assert_includes result.stdout, "total 3.0k "
  end

  it "reply-tokens は最後の返事の本文が記録に書かれるまで待ってから数える" do
    call = ->(id, type) { { "type" => "assistant", "message" => { "id" => id, "usage" => token_usage(output: 100), "content" => [{ "type" => type }] } } }
    path = transcript([prompt, call.("a", "tool_use"), prompt([{ "type" => "tool_result" }])])
    writer = Thread.new do
      sleep 0.5
      File.write(path, "#{JSON.generate(call.("b", "text"))}\n", mode: "a")
    end

    result = reply_tokens(path)
    writer.join

    assert_includes result.stdout, "this reply 200 "
  end

  it "reply-tokens は記録か stdin が読めないとき、何も出さずに 0 で終わる" do
    results = [sandbox.path("nowhere.jsonl"), transcript(["not json"]), nil].map { reply_tokens(it) }
    results += [sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "reply-tokens", input: "", env: sandbox.tokens_env)]

    assert_equal [[0, "", ""]] * 4, results.map { [it.exit_code, it.stdout, it.stderr] }
  end

  it "--help で使い方を出し、知らない引数は道具の名前つきの文で 1 で終わる" do
    help = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "--help")
    wrong = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "nope")
    too_many = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "tokens", "a", "b")

    assert_equal [0, true, true], [help.exit_code, help.stdout.include?("usage: statusline.rb"), help.stdout.include?("tokens [<transcript>]")]
    assert_equal [1, "statusline: usage: statusline.rb [reply-tokens | pace | usage [<terminal>] | tokens [<transcript>] | context [<transcript>]]\n"], [wrong.exit_code, wrong.stderr]
    assert_equal [1, "statusline: usage: statusline.rb [reply-tokens | pace | usage [<terminal>] | tokens [<transcript>] | context [<transcript>]]\n"], [too_many.exit_code, too_many.stderr]
  end
end
