require "minitest/autorun"
require_relative "support/sandbox"

describe "run_tests.rb" do
  RUN_TESTS = File.expand_path("../run_tests.rb", __dir__)
  PASSING_RUBY = "exit 0\n".freeze
  FAILING_RUBY = "puts 'broken here'\nexit 1\n".freeze

  before do
    @sandbox = Sandbox.new
    @sandbox.git(@sandbox.root, "init", "-q")
  end

  after { @sandbox.cleanup }

  def run_tests(*args)
    @sandbox.run([RUN_TESTS, *args])
  end

  it "Ruby の *_test.rb と Python の test_*.py を両方走らせ、全部通れば 0 で終わる" do
    @sandbox.write("a/one_test.rb", PASSING_RUBY)
    @sandbox.write("b/test_two.py", "import sys\nsys.exit(0)\n")
    result = run_tests
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "ok    a/one_test.rb"
    assert_includes result.stdout, "ok    b/test_two.py"
    assert_includes result.stdout, "2 files, 0 failed"
  end

  it "落ちたファイルは FAIL とその出力を出し、1 で終わる" do
    @sandbox.write("good_test.rb", PASSING_RUBY)
    @sandbox.write("bad_test.rb", FAILING_RUBY)
    result = run_tests
    assert_equal 1, result.exit_code
    assert_includes result.stdout, "FAIL  bad_test.rb"
    assert_includes result.stdout, "      broken here"
    assert_includes result.stdout, "2 files, 1 failed"
  end

  it "support/ の下のファイルはテストとして走らせない" do
    @sandbox.write("test/support/helper_test.rb", FAILING_RUBY)
    @sandbox.write("test/real_test.rb", PASSING_RUBY)
    result = run_tests
    assert_equal 0, result.exit_code, result.output
    refute_includes result.stdout, "helper_test.rb"
  end

  it "git が無視するファイルは走らせない" do
    @sandbox.write(".gitignore", "ignored_test.rb\n")
    @sandbox.write("ignored_test.rb", FAILING_RUBY)
    result = run_tests
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "0 files, 0 failed"
  end

  it "各テストをリポジトリのトップで走らせる" do
    @sandbox.write("deep/dir/where_test.rb", "exit(Dir.exist?('deep') ? 0 : 1)\n")
    result = @sandbox.run([RUN_TESTS], chdir: @sandbox.path("deep"))
    assert_equal 0, result.exit_code, result.output
  end

  it "--help で使い方を出す" do
    result = run_tests("--help")
    assert_equal 0, result.exit_code
    assert_includes result.stdout, "usage: run_tests.rb"
  end

  it "知らない引数は、道具の名前つきの文で 2 で終わる" do
    result = run_tests("--what")
    assert_equal 2, result.exit_code
    assert_equal "run_tests.rb: unknown argument: --what\n", result.stderr
  end
end
