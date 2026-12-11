require "minitest/autorun"
require_relative "support/run_tests_world"

describe "run_tests.rb" do
  before { @world = RunTestsWorld.new }
  after { @world.cleanup }

  it "Ruby の *_test.rb と Python の test_*.py を両方走らせ、全部通れば 0 で終わる" do
    @world.passing_test("a/one_test.rb")
    @world.passing_test("b/test_two.py")
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "ok    a/one_test.rb"
    assert_includes result.stdout, "ok    b/test_two.py"
    assert_includes result.stdout, "2 files, 0 failed"
  end

  it "落ちたファイルは FAIL とその出力を出し、1 で終わる" do
    @world.passing_test("good_test.rb")
    @world.failing_test("bad_test.rb")
    result = @world.run
    assert_equal 1, result.exit_code
    assert_includes result.stdout, "FAIL  bad_test.rb"
    assert_includes result.stdout, "      broken here"
    assert_includes result.stdout, "2 files, 1 failed"
  end

  it "support/ の下のファイルはテストとして走らせない" do
    @world.failing_test("test/support/helper_test.rb")
    @world.passing_test("test/real_test.rb")
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    refute_includes result.stdout, "helper_test.rb"
  end

  it "git が無視するファイルは走らせない" do
    @world.gitignore("ignored_test.rb")
    @world.failing_test("ignored_test.rb")
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "0 files, 0 failed"
  end

  it "どのフォルダで打っても、各テストをリポジトリのトップで走らせる" do
    @world.test_passing_only_at_the_top("deep/dir/where_test.rb")
    result = @world.run(from: "deep/dir")
    assert_equal 0, result.exit_code, result.output
  end

  it "--help で使い方を出し、知らない引数は道具の名前つきの文で 1 で終わる" do
    assert_includes @world.run("--help").stdout, "usage: run_tests.rb"
    result = @world.run("--what")
    assert_equal 1, result.exit_code
    assert_equal "run_tests.rb: unknown argument: --what\n", result.stderr
  end
end
