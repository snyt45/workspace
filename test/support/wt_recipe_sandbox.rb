require_relative "sandbox"

class WtRecipeSandbox < Sandbox
  RECIPES = File.join(DOTFILES, "wt/work")

  HcBgCall = Data.define(:folder, :args)
  Setup = Data.define(:info, :hc_bg_calls, :switches, :exit_code)
  Teardown = Data.define(:commands, :exit_code)

  def initialize(repository)
    super()
    @recipe = File.join(RECIPES, repository, ".wt.sh")
    @worktree = folder("feat-a")
    folder("feat-a/apps/core-spa")
    fake_command("wt", replies: { "name" => "feat-a\n" }, then_ruby: 'print ARGV[1] if ARGV.first == "free-port"')
    fake_command("hc-bg", then_ruby: log_to_order + '; print ARGV[1] if ARGV.first == "start"')
    fake_command("portless-switch", then_ruby: log_to_order)
    fake_command("mise")
    fake_command("docker", then_ruby: log_to_order)
  end

  def run_wt_setup
    result = run(["sh", "-ec", '. "$0"; wt_setup', @recipe], chdir: @worktree)
    info = calls("wt").select { it.first == "info" }.flat_map { it.drop(1) }.to_h { it.split("=", 2) }
    hc_bg_calls = calls("hc-bg").zip(call_folders("hc-bg")).map { |argv, cwd| HcBgCall.new(folder: File.basename(cwd), args: argv.join(" ")) }
    Setup.new(info:, hc_bg_calls:, switches: calls("portless-switch"), exit_code: result.exit_code)
  end

  def run_wt_teardown
    result = run(["sh", "-ec", '. "$0"; wt_teardown', @recipe], chdir: @worktree)
    commands = File.readlines(path("order"), chomp: true)
    Teardown.new(commands:, exit_code: result.exit_code)
  end

  private

  def log_to_order = %(File.open(#{path("order").dump}, "a") { it.puts([NAME, *ARGV].join(" ")) })
end
