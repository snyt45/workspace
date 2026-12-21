require "json"
require "shellwords"
require_relative "sandbox"

class StatuslineSandbox < Sandbox
  STATUSLINE = File.join(DOTFILES, "claude/.claude/statusline.rb")
  TERMINAL = "T1"

  # 取得は PATH 上の偽の ps・sysctl・vm_stat・df が返す: cpu 20%・mem 50%・disk 70%
  PAGE = 16_384
  VM_STAT = <<~TEXT
    Mach Virtual Memory Statistics: (page size of #{PAGE} bytes)
    Pages purgeable:                                  50.
    Pages wired down:                                100.
    Anonymous pages:                                 400.
    Pages occupied by compressor:                     50.
  TEXT
  DF = "Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/disk3s5 100 70 30 70% /System/Volumes/Data\n"

  # cols: hc get が返す端末の幅。nil は herdr の外（$HC_TERMINAL_ID なし）
  # labels: hc get が返す、今の端末のラベル。effort: JSON に渡る努力の水準（nil は渡らない）。on_label: hc label が実行する ruby
  CONTRACTS = {
    subscription: {},
    api: { "ANTHROPIC_API_KEY" => "sk-fake" },
    go: { "ANTHROPIC_BASE_URL" => "https://opencode.ai/inference/go", "ANTHROPIC_AUTH_TOKEN" => "go-fake-token" }
  }.freeze
  # 理由: 本物の環境の ANTHROPIC_* が混ざると契約の選び方が変わるので、毎回 nil で消してから足す
  NO_CONTRACT = { "ANTHROPIC_API_KEY" => nil, "ANTHROPIC_BASE_URL" => nil, "ANTHROPIC_AUTH_TOKEN" => nil }.freeze

  def contract_env(contract) = NO_CONTRACT.merge(CONTRACTS.fetch(contract))

  # 理由: curl（Go の使用量 API）の偽物: body を返し、標準入力に渡された設定を curl.stdin に残す
  def fake_go_usage(body, exit_code: 0)
    fake_command("curl", replies: { "" => body }, exit_code:,
                         then_ruby: %(File.write(File.join(BIN, "curl.stdin"), STDIN.read)))
  end

  def curl_stdin = File.exist?(path("bin/curl.stdin")) ? read("bin/curl.stdin") : ""

  def line(model: "Opus 5.5", cols: nil, effort: nil, labels: {}, on_label: "", contract: :subscription, transcript: nil, session_id: nil, **percents)
    fake_system_commands
    fake_command("hc", replies: { "get #{TERMINAL}" => { "cols" => cols, "labels" => labels }.to_json }, then_ruby: on_label) if cols
    env = contract_env(contract).merge("TMPDIR" => folder("tmp"), "HC_TERMINAL_ID" => cols && TERMINAL)
    run_ruby(STATUSLINE, input: status_json(model, effort, percents, transcript, session_id).to_json, env:).stdout
  end

  def write_transcript(entries, name: "transcript.jsonl")
    lines = entries.map { it.is_a?(String) ? it : JSON.generate(it) }
    write(name, lines.empty? ? "" : "#{lines.join("\n")}\n")
  end

  def tokens_env(env = {})
    contract_env(:subscription).merge("TMPDIR" => folder("tmp"), "CLAUDE_CODE_SESSION_ID" => nil).merge(env)
  end

  def tokens(*args, env: {})
    run_ruby(STATUSLINE, "tokens", *args, env: tokens_env(env))
  end

  def tokens_via_shell(env: {})
    run(["sh", "-c", "#{Shellwords.escape(RbConfig.ruby)} #{Shellwords.escape(STATUSLINE)} tokens"], env: tokens_env(env))
  end

  # 裏で付けるので、hc label が呼ばれるのを少し待つ（呼ばれないことを確かめるときは、同じだけ待って空を確かめる）
  def label_calls(wait: 1.0)
    deadline = Time.now + wait
    sleep 0.05 until Time.now > deadline || calls("hc").any? { it.first == "label" }
    sleep 0.2
    calls("hc").select { it.first == "label" }
  end

  def fake_system_commands
    fake_command("ps", replies: { "-A -o %cpu" => "%CPU\n 50.0\n150.0\n" })
    fake_command("sysctl", replies: { "-n hw.ncpu" => "10\n", "-n hw.memsize" => "#{PAGE * 1000}\n" })
    fake_command("vm_stat", replies: { "" => VM_STAT })
    fake_command("df", replies: { "-k /System/Volumes/Data" => DF })
  end

  def make_cache_stale = File.utime(Time.now - 60, Time.now - 60, path("tmp/statusline-system.json"))
  def screen_line(**percents) = line(**percents).gsub(/\e\[[0-9;]*m/, "")

  def usage(*screen_lines, contract: :subscription)
    fake_command("hc", replies: { "read --lines 0 #{TERMINAL}" => screen_lines.map { "#{it}\n" }.join })
    run_ruby(STATUSLINE, "usage", env: contract_env(contract).merge("HC_TERMINAL_ID" => TERMINAL, "TMPDIR" => folder("tmp")))
  end

  def usage_when_hc_fails
    fake_command("hc", exit_code: 1)
    run_ruby(STATUSLINE, "usage", env: contract_env(:subscription).merge("HC_TERMINAL_ID" => TERMINAL))
  end

  private

  def status_json(model, effort, percents, transcript = nil, session_id = nil)
    status = { "model" => { "display_name" => model } }
    status["effort"] = { "level" => effort } if effort
    status["context_window"] = { "used_percentage" => percents[:ctx] } if percents.key?(:ctx)
    status["rate_limits"] = {}
    status["rate_limits"]["five_hour"] = { "used_percentage" => percents[:five_hour] } if percents.key?(:five_hour)
    status["rate_limits"]["seven_day"] = { "used_percentage" => percents[:seven_day] } if percents.key?(:seven_day)
    status["transcript_path"] = transcript if transcript
    status["session_id"] = session_id if session_id
    status
  end
end
