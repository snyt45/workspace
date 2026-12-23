require "json"
require_relative "../../harness/test/sandbox"

class WtRecipeSandbox < Sandbox
  RECIPES = File.join(DOTFILES, "repos/work")

  HcBgCall = Data.define(:folder, :args)
  Run = Data.define(:info, :hc_bg_calls, :commands, :exit_code)

  def initialize(repository)
    super()
    @recipe = File.join(RECIPES, repository, ".wt.sh")
    @worktree = folder("feat-a")
    folder("feat-a/apps/core-spa")
    fake_command("wt", replies: { "name" => "feat-a\n" }, then_ruby: 'print ARGV[1] if ARGV.first == "free-port"')
    fake_command("hc-bg", then_ruby: log_to_order + '; print ARGV[1] if ARGV.first == "start"')
    fake_command("portless-switch", then_ruby: log_to_order)
    fake_command("mise")
    fake_command("portless", replies: { "list" => routes(repository) })
    fake_command("docker", then_ruby: log_to_order)
  end

  def call(*functions)
    File.delete(path("order")) if File.exist?(path("order"))
    result = run(["sh", "-ec", %(. "$0"; #{functions.join('; ')}), @recipe], chdir: @worktree)
    info = calls("wt").select { it.first == "info" }.flat_map { it.drop(1) }.to_h { it.split("=", 2) }
    hc_bg_calls = calls("hc-bg").zip(call_folders("hc-bg")).map { |argv, cwd| HcBgCall.new(folder: File.basename(cwd), args: argv.join(" ")) }
    commands = File.exist?(path("order")) ? File.readlines(path("order"), chomp: true) : []
    Run.new(info:, hc_bg_calls:, commands:, exit_code: result.exit_code)
  end

  private

  def routes(repository)
    app = { "toypo4store-web" => "web.toypo", "toypo-lma-builder" => "lma.toypo" }[repository]
    JSON.generate("routes" => [{ "url" => "http://feat-a.#{app}.localhost", "port" => 4321 }])
  end

  def log_to_order = %(File.open(#{path("order").dump}, "a") { it.puts([NAME, *ARGV].join(" ")) })
end
