require_relative "sandbox"

class WtRecipeSandbox < Sandbox
  RECIPES = File.expand_path("../../../wt/work", __dir__)

  HcBgCall = Struct.new(:folder, :args)
  Setup = Struct.new(:info, :hc_bg_calls, :exit_code)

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
    info = result.stdout.lines.grep(/\Awt-info: /).map { |line| line.chomp.sub("wt-info: ", "").split("=", 2) }.to_h
    hc_bg_calls = calls("hc-bg").zip(call_folders("hc-bg")).map { |argv, cwd| HcBgCall.new(File.basename(cwd), argv.join(" ")) }
    Setup.new(info, hc_bg_calls, result.exit_code)
  end
end
