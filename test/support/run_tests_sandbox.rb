require_relative "sandbox"

class RunTestsSandbox < Sandbox
  RUN_TESTS = File.join(DOTFILES, "scripts/run_tests.rb")
  PASSING_RUBY = "exit 0\n"
  FAILING_RUBY = "puts 'broken here'\nexit 1\n"

  def initialize
    super
    git(root, "init", "-q")
  end

  def passing_test(relative) = write(relative, PASSING_RUBY)
  def failing_test(relative) = write(relative, FAILING_RUBY)
  def test_passing_only_at_the_top(relative) = write(relative, "exit(File.exist?('.git') ? 0 : 1)\n")
  def waiting_test(relative, signal:, wait_for:) = write(relative, <<~RUBY)
    File.write(#{signal.inspect}, "")
    100.times { break if File.exist?(#{wait_for.inspect}); sleep 0.1 }
    exit(File.exist?(#{wait_for.inspect}) ? 0 : 1)
  RUBY
  def gitignore(line) = write(".gitignore", "#{line}\n")
  def run_tests(*args, from: ".") = run([RUN_TESTS, *args], chdir: path(from))
end
