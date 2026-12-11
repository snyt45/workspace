require "json"
require_relative "sandbox"

class StatuslineSandbox < Sandbox
  STATUSLINE = File.join(DOTFILES, "claude/.claude/statusline.rb")
  TERMINAL = "T1".freeze

  def line(model: "Opus 5.5", **percents)
    run_ruby(STATUSLINE, input: status_json(model, percents).to_json).stdout
  end

  def screen_line(**percents)
    line(**percents).gsub(/\e\[[0-9;]*m/, "")
  end

  def usage(*screen_lines)
    fake_command("hc", replies: { "read --lines 0 #{TERMINAL}" => screen_lines.map { |text| "#{text}\n" }.join })
    run_ruby(STATUSLINE, "usage", env: { "HC_TERMINAL_ID" => TERMINAL })
  end

  def usage_when_hc_fails
    fake_command("hc", exit_code: 1)
    run_ruby(STATUSLINE, "usage", env: { "HC_TERMINAL_ID" => TERMINAL })
  end

  private

  def status_json(model, percents)
    status = { "model" => { "display_name" => model } }
    status["context_window"] = { "used_percentage" => percents[:ctx] } if percents.key?(:ctx)
    status["rate_limits"] = {}
    status["rate_limits"]["five_hour"] = { "used_percentage" => percents[:five_hour] } if percents.key?(:five_hour)
    status["rate_limits"]["seven_day"] = { "used_percentage" => percents[:seven_day] } if percents.key?(:seven_day)
    status
  end
end
