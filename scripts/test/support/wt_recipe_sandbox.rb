require "fileutils"
require "open3"
require "tmpdir"

class WtRecipeSandbox
  RECIPES = File.expand_path("../../../wt/work", __dir__)
  FAKE_COMMANDS = {
    "wt" => 'case $1 in name) echo feat-a ;; free-port) echo "$2" ;; esac',
    "hc-bg" => 'printf "%s\t%s\n" "$(basename "$PWD")" "$*" >> "$CALLS"; if [ "$1" = start ]; then echo "feat-a-$2"; fi',
    "mise" => ":",
    "docker" => ":",
  }.freeze

  Result = Struct.new(:info, :hc_bg_calls, :status)
  HcBgCall = Struct.new(:folder, :args)

  def initialize(repository)
    @recipe = File.join(RECIPES, repository, ".wt.sh")
    @root = File.realpath(Dir.mktmpdir)
    @worktree = File.join(@root, "feat-a")
    @commands = File.join(@root, "bin")
    FileUtils.mkdir_p([File.join(@worktree, "apps/core-spa"), @commands])
    FAKE_COMMANDS.each { |name, script| write_command(name, script) }
  end

  def clean_up
    FileUtils.rm_rf(@root)
  end

  def run_wt_setup
    calls = File.join(@root, "hc-bg-calls")
    env = { "PATH" => "#{@commands}:#{ENV['PATH']}", "CALLS" => calls }
    stdout, status = Open3.capture2(env, "sh", "-ec", '. "$0"; wt_setup', @recipe, chdir: @worktree)
    info = stdout.lines.grep(/\Awt-info: /).map { |line| line.chomp.sub("wt-info: ", "").split("=", 2) }.to_h
    hc_bg_calls = File.readlines(calls, chomp: true).map { |line| HcBgCall.new(*line.split("\t", 2)) }
    Result.new(info, hc_bg_calls, status)
  end

  private

  def write_command(name, script)
    path = File.join(@commands, name)
    File.write(path, "#!/bin/sh\n#{script}\n")
    File.chmod(0o755, path)
  end
end
