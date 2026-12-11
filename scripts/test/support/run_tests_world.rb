require_relative "sandbox"

class RunTestsWorld
  RUN_TESTS = File.expand_path("../../run_tests.rb", __dir__)
  PASSING_RUBY = "exit 0\n".freeze
  FAILING_RUBY = "puts 'broken here'\nexit 1\n".freeze
  PASSING_PYTHON = "import sys\nsys.exit(0)\n".freeze

  def initialize
    @sandbox = Sandbox.new
    @sandbox.git(@sandbox.root, "init", "-q")
  end

  def cleanup
    @sandbox.cleanup
  end

  def passing_test(relative)
    @sandbox.write(relative, relative.end_with?(".py") ? PASSING_PYTHON : PASSING_RUBY)
  end

  def failing_test(relative)
    @sandbox.write(relative, FAILING_RUBY)
  end

  def test_passing_only_at_the_top(relative)
    @sandbox.write(relative, "exit(File.exist?('.git') ? 0 : 1)\n")
  end

  def gitignore(line)
    @sandbox.write(".gitignore", "#{line}\n")
  end

  def run(*args, from: ".")
    @sandbox.run([RUN_TESTS, *args], chdir: @sandbox.path(from))
  end
end
