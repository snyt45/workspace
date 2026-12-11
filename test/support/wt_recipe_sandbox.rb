require_relative "sandbox"

class WtRecipeSandbox < Sandbox
  RECIPES = File.join(DOTFILES, "wt/work")

  HcBgCall = Data.define(:folder, :args)
  Setup = Data.define(:info, :hc_bg_calls, :exit_code)

  def initialize(repository)
    super()
    @recipe = File.join(RECIPES, repository, ".wt.sh")
    @worktree = folder("feat-a")
    folder("feat-a/apps/core-spa")
    fake_command("wt", replies: { "name" => "feat-a\n" }, then_ruby: 'print ARGV[1] if ARGV.first == "free-port"')
    fake_command("hc-bg", then_ruby: 'print ARGV[1] if ARGV.first == "start"')
    fake_command("mise")
    fake_command("docker")
  end

  def run_wt_setup
    result = run(["sh", "-ec", '. "$0"; wt_setup', @recipe], chdir: @worktree)
    info = result.stdout.lines(chomp: true).grep(/\Awt-info: /).to_h { it.delete_prefix("wt-info: ").split("=", 2) }
    hc_bg_calls = calls("hc-bg").zip(call_folders("hc-bg")).map { |argv, cwd| HcBgCall.new(folder: File.basename(cwd), args: argv.join(" ")) }
    Setup.new(info:, hc_bg_calls:, exit_code: result.exit_code)
  end
end
