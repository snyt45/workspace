require "json"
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
  def line(model: "Opus 5.5", cols: nil, effort: nil, labels: {}, on_label: "", **percents)
    fake_system_commands
    fake_command("hc", replies: { "get #{TERMINAL}" => { "cols" => cols, "labels" => labels }.to_json }, then_ruby: on_label) if cols
    env = { "TMPDIR" => folder("tmp"), "HC_TERMINAL_ID" => cols && TERMINAL }
    run_ruby(STATUSLINE, input: status_json(model, effort, percents).to_json, env:).stdout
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

  def usage(*screen_lines)
    fake_command("hc", replies: { "read --lines 0 #{TERMINAL}" => screen_lines.map { "#{it}\n" }.join })
    run_ruby(STATUSLINE, "usage", env: { "HC_TERMINAL_ID" => TERMINAL })
  end

  def usage_when_hc_fails
    fake_command("hc", exit_code: 1)
    run_ruby(STATUSLINE, "usage", env: { "HC_TERMINAL_ID" => TERMINAL })
  end

  private

  def status_json(model, effort, percents)
    status = { "model" => { "display_name" => model } }
    status["effort"] = { "level" => effort } if effort
    status["context_window"] = { "used_percentage" => percents[:ctx] } if percents.key?(:ctx)
    status["rate_limits"] = {}
    status["rate_limits"]["five_hour"] = { "used_percentage" => percents[:five_hour] } if percents.key?(:five_hour)
    status["rate_limits"]["seven_day"] = { "used_percentage" => percents[:seven_day] } if percents.key?(:seven_day)
    status
  end
end
