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

  def context(*args, env: {}) = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "context", *args, env: sandbox.tokens_env(env))

  def reply_message(path) = JSON.parse(reply_tokens(path).stdout).fetch("systemMessage")

  def context_notice(input) = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "context-notice", input:, env: sandbox.tokens_env)

  def notice_for(path) = context_notice(JSON.generate("hook_event_name" => "UserPromptSubmit", "transcript_path" => path))

  def sized(size, name: "context#{size}.jsonl")
    transcript([
      assistant(token_usage(input: 250_000), id: "earlier"),
      assistant(token_usage(input: 1, cache_creation: 2, cache_read: size - 3, output: 9_000), id: "last"),
      assistant(token_usage, id: "api_error")
    ], name:)
  end

  it "ステータス行は、会話が 20 万トークンを超えていても、超えた印と tok を出さず、記録なしの時と同じ表示にする" do
    expected = sandbox.line(ctx: 12.5, five_hour: 62.5)

    assert_equal expected, sandbox.line(ctx: 12.5, five_hour: 62.5, transcript: sized(300_000))
  end

  it "ステータス行は stdin の transcript_path を session_id の一時ファイルに残し、context は引数なしでそれを読む" do
    path = sized(150_000)
    sandbox.line(transcript: path, session_id: "session-A")

    assert_equal path, File.read(sandbox.path("tmp", "statusline-transcript-session-A"))

    result = context(env: { "CLAUDE_CODE_SESSION_ID" => "session-A" })
    assert_equal [0, "context 150000 within 200000\n", ""], [result.exit_code, result.stdout, result.stderr]
  end

  it "一時ファイルに書けない session_id でも、ステータス行は同じ表示を出す" do
    expected = sandbox.line(ctx: 12.5, five_hour: 62.5)

    assert_equal expected, sandbox.line(ctx: 12.5, five_hour: 62.5, transcript: sized(1_000), session_id: "no_such_folder/session")
  end

  it "context は、最後の返事の入力トークンが 20 万を超えた時だけ over と出す（積み上げや出力では超えない）" do
    seen = [200_000, 200_001].map { context(sized(it)).stdout }

    assert_equal ["context 200000 within 200000\n", "context 200001 over 200000\n"], seen
  end

  it "context は空の状態ファイルと読めない状態ファイルに、それぞれ理由を出して 1 で終わる" do
    empty_state = sandbox.write("tmp/statusline-transcript-session-empty", "\n")
    empty = context(env: { "CLAUDE_CODE_SESSION_ID" => "session-empty" })
    assert_equal [1, ""], [empty.exit_code, empty.stdout]
    assert_equal "statusline: no transcript path recorded for this session: #{empty_state}\n", empty.stderr

    unreadable_state = sandbox.write("tmp/statusline-transcript-session-locked", "/tmp/some.jsonl\n")
    File.chmod(0o000, unreadable_state)
    begin
      locked = context(env: { "CLAUDE_CODE_SESSION_ID" => "session-locked" })
    ensure
      File.chmod(0o600, unreadable_state)
    end
    assert_equal [1, ""], [locked.exit_code, locked.stdout]
    assert_match(/\Astatusline: cannot read recorded transcript: #{Regexp.escape(unreadable_state)} /, locked.stderr)

    bad_state = sandbox.write("tmp/statusline-transcript-session-bad", "\xFF\n".b)
    bad = context(env: { "CLAUDE_CODE_SESSION_ID" => "session-bad" })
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

  it "context は読めない記録・usage の無い記録・鍵の無い呼び出しに、理由を出して 1 で終わる" do
    missing_path = sandbox.path("nowhere.jsonl")
    missing = context(missing_path)
    assert_equal [1, "", "statusline: no transcript file: #{missing_path}\n"], [missing.exit_code, missing.stdout, missing.stderr]

    broken_path = transcript(["not json"], name: "broken.jsonl")
    broken = context(broken_path)
    assert_equal [1, ""], [broken.exit_code, broken.stdout]
    assert_match(/\Astatusline: cannot read transcript #{Regexp.escape(broken_path)}: /, broken.stderr)

    no_usage_path = transcript([{ "type" => "user", "message" => {} }, assistant({}, id: "empty")], name: "no_usage.jsonl")
    no_usage = context(no_usage_path)
    assert_equal [1, "", "statusline: no usage in transcript: #{no_usage_path}\n"], [no_usage.exit_code, no_usage.stdout, no_usage.stderr]

    no_env = context
    assert_equal [1, ""], [no_env.exit_code, no_env.stdout]
    assert_match(/\Astatusline: CLAUDE_CODE_SESSION_ID is not set/, no_env.stderr)

    no_state = context(env: { "CLAUDE_CODE_SESSION_ID" => "session-none" })
    assert_equal [1, ""], [no_state.exit_code, no_state.stdout]
    assert_match(/\Astatusline: no recorded transcript for this session: /, no_state.stderr)

    invalid_path = sandbox.write("invalid_utf8.jsonl", "\xFF\n".b)
    invalid = context(invalid_path)
    assert_equal [1, ""], [invalid.exit_code, invalid.stdout]
    assert_match(/\Astatusline: cannot read transcript #{Regexp.escape(invalid_path)}: invalid byte sequence in UTF-8/, invalid.stderr)

    locked_path = transcript([assistant(token_usage(input: 1))], name: "locked.jsonl")
    File.chmod(0o000, locked_path)
    begin
      locked = context(locked_path)
    ensure
      File.chmod(0o600, locked_path)
    end
    assert_equal [1, ""], [locked.exit_code, locked.stdout]
    assert_match(/\Astatusline: cannot read transcript #{Regexp.escape(locked_path)}: /, locked.stderr)

    overflow_path = transcript([%({"type":"assistant","message":{"id":"msg_overflow","usage":{"input_tokens":1e400}}})], name: "overflow_tokens.jsonl")
    overflow = context(overflow_path)
    assert_equal [1, "", "statusline: cannot read transcript #{overflow_path}: Infinity\n"], [overflow.exit_code, overflow.stdout, overflow.stderr]
  end

  def prompt(content = "次を頼む", **extra) = { "type" => "user", "message" => { "content" => content } }.merge(extra.transform_keys(&:to_s))

  def call_with_text(usage) = { "type" => "assistant", "message" => { "usage" => usage, "content" => [{ "type" => "text" }] } }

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
    assert_equal({ "systemMessage" => "tokens: this reply 5.0k (90% cached) · total 11.0k (68% cached) · context 1.0k" }, JSON.parse(result.stdout))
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

  it "reply-tokens は会話が 20 万トークンを超えている間だけ、同じ行に超えたことと引き継ぐことを足す" do
    within, over = [200_000, 200_001].map { reply_message(sized(it)) }

    assert_match(/ · context 200\.0k\z/, within)
    assert_match(/\Atokens: this reply .+ · total .+ · context 200\.0k ⚠ 会話が20万トークンを超えている。引き継ぐ\z/, over)
  end

  it "reply-tokens は同じ message.id を1回だけ数え、usage の無い欄は 0 と数える" do
    first = token_usage(input: 3_000, cache_creation: 500, cache_read: 7_000, output: 1_500)
    second = { "input_tokens" => 200, "cache_read_input_tokens" => 300, "output_tokens" => 100 }
    path = transcript([
      "", "[]", assistant(first, id: "msg_a"), assistant(first, id: "msg_a"), assistant(second, id: "msg_b"),
      { "type" => "assistant", "message" => { "usage" => token_usage(output: 40) } },
      { "type" => "assistant", "message" => [] },
      { "type" => "assistant", "message" => { "id" => "msg_bad_fields", "usage" => [] } },
      { "type" => "user", "message" => { "usage" => token_usage(input: 999_999) } },
      { "type" => "assistant", "message" => { "content" => [{ "type" => "text" }] } }
    ])

    assert_includes reply_message(path), "total 12.6k (66% cached)"
  end

  it "量の単位は元の量で決め、1,000 未満はそのまま、1,000 以上は k、1,000,000 以上は M で小数1桁に四捨五入する" do
    { 999 => "999", 1_000 => "1.0k", 12_345 => "12.3k", 999_950 => "1000.0k", 1_000_000 => "1.0M", 1_250_000 => "1.3M" }.each do |amount, shown|
      path = transcript([prompt, call_with_text(token_usage(input: amount))], name: "t#{amount}.jsonl")
      assert_includes reply_message(path), "total #{shown} (0% cached)", amount.to_s
    end
  end

  it "キャッシュの割合は100倍して整数に四捨五入し、分母が 0 なら 0% にする" do
    { { cache_creation: 1, cache_read: 2, output: 1 } => "4 (67% cached)", { output: 5 } => "5 (0% cached)",
      { input: 1, cache_read: 99 } => "100 (99% cached)", { input: 7, cache_read: 1 } => "8 (13% cached)" }.each_with_index do |(usage, shown), i|
      path = transcript([prompt, call_with_text(token_usage(**usage))], name: "ratio#{i}.jsonl")
      assert_includes reply_message(path), "total #{shown}", shown
    end
  end

  it "context-notice は会話が 20 万トークンを超えている間、会話の量と引き継ぐことを、止めずに AI への追加の文脈として出す" do
    result = notice_for(sized(250_000))

    assert_equal [0, ""], [result.exit_code, result.stderr]
    assert_equal({ "hookSpecificOutput" => { "hookEventName" => "UserPromptSubmit",
                                             "additionalContext" => "会話が20万トークンを超えている（今 250.0k）。引き継ぐ: リードなら handoff スキルを呼び、ほかは区切りのいい所で新しい会話にする。" } },
                 JSON.parse(result.stdout))
  end

  it "context-notice は、圧縮の区切りの後に返事が記録されるまでは、圧縮前の量で超えたと伝えず、後の返事が超えればまた伝える" do
    boundary = { "type" => "system", "subtype" => "compact_boundary", "isSidechain" => false }
    summary = prompt("summary", isCompactSummary: true)
    compacted = [assistant(token_usage(input: 250_000), id: "before"), boundary, summary]
    again = compacted + [assistant(token_usage(input: 210_000), id: "after")]

    assert_equal "", notice_for(transcript(compacted, name: "compacted.jsonl")).stdout
    assert_includes notice_for(transcript(again, name: "again.jsonl")).stdout, "今 210.0k"
  end

  it "context-notice は 20 万トークン以下の間と、記録か stdin が読めない時は、何も出さずに 0 で終わる" do
    paths = [sized(200_000), sandbox.path("nowhere.jsonl"), transcript(["not json"], name: "broken.jsonl"), transcript([], name: "empty.jsonl"), nil]
    results = paths.map { notice_for(it) } + [context_notice("")]

    assert_equal [[0, "", ""]] * 6, results.map { [it.exit_code, it.stdout, it.stderr] }
  end

  describe "tool-notice（道具の後に、会話の量を知らせる）" do
    def tool_reply(size, id, sidechain: false)
      usage = token_usage(input: 1, cache_read: size - 1)
      lines = [{ "type" => "thinking" }, { "type" => "tool_use", "id" => "toolu_#{id}" }, { "type" => "tool_use", "id" => "toolu_#{id}b" }]
      lines.map { { "type" => "assistant", "isSidechain" => sidechain, "message" => { "id" => id, "usage" => usage, "content" => [it] } } }
    end

    def tool_input(path, id, **extra)
      JSON.generate({ "hook_event_name" => "PostToolBatch", "transcript_path" => path, "tool_calls" => [{ "tool_use_id" => "toolu_#{id}" }] }.merge(extra.transform_keys(&:to_s)))
    end

    def tool_notice(input) = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "tool-notice", input:, env: sandbox.tokens_env)

    def told(*sizes)
      path = transcript(sizes.each_with_index.flat_map { |size, i| size == :compact ? [{ "type" => "system", "subtype" => "compact_boundary" }] : tool_reply(size, "m#{i}") }, name: "#{sizes.join("-")}.jsonl")
      result = tool_notice(tool_input(path, "m#{sizes.size - 1}b"))
      assert_equal [0, ""], [result.exit_code, result.stderr]
      return if result.stdout.empty?

      output = JSON.parse(result.stdout).fetch("hookSpecificOutput")
      assert_equal "PostToolBatch", output.fetch("hookEventName")
      output.fetch("additionalContext")
    end

    let(:delegate) { "大きい物は丸ごと読まずサブエージェントに任せると、会話に入る量が少なくて済む。" }
    let(:hand_over) { "区切りを付けて引き継ぐ量になっている（引き継ぎ方: リードなら handoff スキルを呼び、ほかは区切りのいい所で新しい会話にする）。" }

    it "10万・15万を初めて超えた時に、今の量と、サブエージェントに任せることを伝える" do
      assert_equal "会話が10万トークンを超えた（今 100.0k）。#{delegate}", told(90_000, 100_001)
      assert_equal "会話が15万トークンを超えた（今 151.0k）。#{delegate}", told(140_000, 151_000)
    end

    it "20万を初めて超えた時に、今の量と、引き継ぐことを伝える" do
      assert_equal "会話が20万トークンを超えた（今 201.0k）。#{hand_over}", told(190_000, 201_000)
    end

    it "前の道具の時から2万以上増えていれば、増えた量と今の量を伝える" do
      assert_equal "会話が前の道具の時から 20.0k 増えた（今 60.0k）。", told(40_000, 60_000)
    end

    it "複数の節目を超えた時と、超えて2万以上増えた時は、1つにまとめる" do
      assert_equal "会話が20万トークンを超えた（今 210.0k、前の道具の時から 120.0k 増えた）。#{hand_over}", told(90_000, 210_000)
    end

    it "節目を超えず、増えた量が2万未満なら、何も出さない（超えた後の回も出さない）" do
      assert_nil told(80_000, 99_999)
      assert_nil told(90_000, 100_000)
      assert_nil told(101_000, 102_000)
      assert_nil told(201_000, 202_000)
    end

    it "比べる返事が無い時は節目だけを見て、圧縮の区切りより前の返事とは比べない" do
      assert_nil told(90_000)
      assert_equal "会話が10万トークンを超えた（今 120.0k）。#{delegate}", told(120_000)
      assert_equal "会話が10万トークンを超えた（今 120.0k）。#{delegate}", told(130_000, :compact, 120_000)
      assert_nil told(20_000, :compact, 60_000)
    end

    it "今の道具より後の返事と、サブエージェントの行は比べない" do
      path = transcript(tool_reply(90_000, "a") + tool_reply(300_000, "side", sidechain: true) + tool_reply(101_000, "b") + tool_reply(160_000, "c"))

      assert_includes tool_notice(tool_input(path, "b")).stdout, "10万トークンを超えた（今 101.0k）"
    end

    it "今の道具の呼び出しが遅れて記録されても、少し待って知らせる" do
      path = transcript(tool_reply(90_000, "a"))
      writer = Thread.new do
        sleep 0.2
        File.write(path, tool_reply(101_000, "b").map { "#{JSON.generate(it)}\n" }.join, mode: "a")
      end

      result = tool_notice(tool_input(path, "b"))
      writer.join

      assert_includes result.stdout, "今 101.0k"
    end

    it "サブエージェントの中・記録が読めない・今の呼び出しが記録に無い・入力が壊れている時は、何も出さずに 0 で終わる" do
      path = transcript(tool_reply(90_000, "a") + tool_reply(150_001, "b"))
      inputs = [tool_input(path, "b", agent_id: "sub"), tool_input(sandbox.path("nowhere.jsonl"), "b"), tool_input(transcript(["not json"], name: "broken.jsonl"), "b"), tool_input(path, "missing"), ""]
      results = inputs.map { tool_notice(it) }

      assert_equal [[0, "", ""]] * 5, results.map { [it.exit_code, it.stdout, it.stderr] }
    end
  end

  it "--help で使い方を出し、知らない引数は道具の名前つきの文で 1 で終わる" do
    help = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "--help")
    wrong = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "nope")
    too_many = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "context", "a", "b")

    assert_equal [0, true, true], [help.exit_code, help.stdout.include?("usage: statusline.rb"), help.stdout.include?("context-notice")]
    assert_equal [1, "statusline: usage: statusline.rb [reply-tokens | context-notice | tool-notice | pace | usage [<terminal>] | context [<transcript>]]\n"], [wrong.exit_code, wrong.stderr]
    assert_equal [1, "statusline: usage: statusline.rb [reply-tokens | context-notice | tool-notice | pace | usage [<terminal>] | context [<transcript>]]\n"], [too_many.exit_code, too_many.stderr]
  end
end
