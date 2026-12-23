require "fileutils"
require_relative "../../harness/test/sandbox"

class RunTestsSandbox < Sandbox
  RUN_TESTS = File.join(DOTFILES, "scripts/run_tests.rb")
  PASSING_RUBY = "exit 0\n"
  FAILING_RUBY = "puts 'broken here'\nexit 1\n"

  def initialize
    super
    git(root, "init", "-q")
    FileUtils.mkdir_p(path("tmp"))
  end

  def passing_test(relative) = write(relative, PASSING_RUBY)
  def failing_test(relative) = write(relative, FAILING_RUBY)
  def test_passing_only_at_the_top(relative) = write(relative, "exit(File.exist?('.git') ? 0 : 1)\n")
  def waiting_test(relative, signal:, wait_for:) = write(relative, <<~RUBY)
    File.write(#{signal.inspect}, "")
    100.times { break if File.exist?(#{wait_for.inspect}); sleep 0.1 }
    exit(File.exist?(#{wait_for.inspect}) ? 0 : 1)
  RUBY
  def hanging_test(relative, child_pid_file:) = write(relative, <<~RUBY)
    puts "started"
    $stdout.flush
    child = 'trap("TERM", "IGNORE"); File.write(#{child_pid_file.inspect}, Process.pid); sleep'
    Process.spawn(RbConfig.ruby, "-e", child, pgroup: true)
    sleep 0.1 until File.exist?(#{child_pid_file.inspect})
    trap("TERM", "IGNORE")
    sleep
  RUBY
  def gitignore(line) = write(".gitignore", "#{line}\n")
  def run_tests(*args, from: ".", env: {}) = run([RUN_TESTS, *args], chdir: path(from), env: { "TMPDIR" => path("tmp") }.merge(env))
  def run_tests_logs = Dir.glob(File.join(path("tmp"), "run_tests-*", "*"))

  def stop_run_tests_with(signal, after_file:, env: {})
    FileUtils.mkdir_p(path("tmp"))
    out = path("run.out")
    pid = Process.spawn(Sandbox::GIT_IDENTITY.merge("TMPDIR" => path("tmp")).merge(env), RbConfig.ruby, RUN_TESTS, chdir: root, [:out, :err] => out)
    sleep 0.1 until File.exist?(after_file)
    Process.kill(signal, pid)
    _, status = Process.wait2(pid)
    Run.new(File.read(out), "", status.exitstatus || 128 + status.termsig.to_i)
  end
end
