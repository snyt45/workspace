require_relative "sandbox"

class RunTestsSandbox < Sandbox
  RUN_TESTS = File.expand_path("../../run_tests.rb", __dir__)
  PASSING_RUBY = "exit 0\n".freeze
  FAILING_RUBY = "puts 'broken here'\nexit 1\n".freeze
  PASSING_PYTHON = "import sys\nsys.exit(0)\n".freeze

  def initialize
    super
    git(root, "init", "-q")
  end

  def passing_test(relative)
    write(relative, relative.end_with?(".py") ? PASSING_PYTHON : PASSING_RUBY)
  end

  def failing_test(relative)
    write(relative, FAILING_RUBY)
  end

  def test_passing_only_at_the_top(relative)
    write(relative, "exit(File.exist?('.git') ? 0 : 1)\n")
  end

  def gitignore(line)
    write(".gitignore", "#{line}\n")
  end

  def run_tests(*args, from: ".")
    run([RUN_TESTS, *args], chdir: path(from))
  end
end
