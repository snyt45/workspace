require "minitest/autorun"
require_relative "../support/run_tests_sandbox"

describe "run_tests.rb" do
  let(:sandbox) { RunTestsSandbox.new }
  after { sandbox.cleanup }

  it "落ちたファイルは FAIL とその出力を出し、1 で終わる" do
    sandbox.passing_test("good_test.rb")
    sandbox.failing_test("bad_test.rb")
    result = sandbox.run_tests
    assert_equal 1, result.exit_code
    assert_includes result.stdout, "FAIL  bad_test.rb"
    assert_includes result.stdout, "      broken here"
    assert_includes result.stdout, "2 files, 1 failed"
  end

  it "上限を超えたファイルは、止めて FAIL と時間切れを出し、ほかは最後まで走らせる" do
    sandbox.hanging_test("a_hang_test.rb", child_pid_file: sandbox.path("child.pid"))
    sandbox.passing_test("b_pass_test.rb")
    result = sandbox.run_tests(env: { "RUN_TESTS_TIME_LIMIT" => "2" })
    assert_equal 1, result.exit_code
    assert_includes result.stdout, "FAIL  a_hang_test.rb"
    assert_includes result.stdout, "      started"
    assert_includes result.stdout, "      timed out after 2 s"
    assert_includes result.stdout, "ok    b_pass_test.rb"
    assert_includes result.stdout, "2 files, 1 failed"
  end

  it "時間切れの時、そのテストが起動した子のプロセスも残さない" do
    sandbox.hanging_test("hang_test.rb", child_pid_file: sandbox.path("child.pid"))
    sandbox.run_tests(env: { "RUN_TESTS_TIME_LIMIT" => "3" })
    child = File.read(sandbox.path("child.pid")).to_i
    assert_operator child, :>, 0
    50.times { break unless (Process.kill(0, child) rescue false); sleep 0.1 }
    assert_raises(Errno::ESRCH) { Process.kill(0, child) }
  end

  it "TERM で止められたら、走らせているテストの子と孫も残さない" do
    sandbox.hanging_test("a_hang_test.rb", child_pid_file: sandbox.path("child.pid"))
    stopped = sandbox.stop_run_tests_with("TERM", after_file: sandbox.path("child.pid"))
    child = File.read(sandbox.path("child.pid")).to_i
    assert_operator child, :>, 0
    refute_equal 0, stopped.exit_code
    50.times { break unless (Process.kill(0, child) rescue false); sleep 0.1 }
    assert_raises(Errno::ESRCH) { Process.kill(0, child) }
  end

  it "渡した場所の1つにテストが無ければ、何も走らせず、場所の名前を出して 1 で終わる" do
    sandbox.passing_test("test/a_test.rb")
    result = sandbox.run_tests("test", "nowhere")
    assert_equal 1, result.exit_code
    assert_equal "", result.stdout
    assert_equal "run_tests.rb: no test under nowhere\n", result.stderr
  end

  it "--changed は、GATE_FILES が無いか空なら、理由を出して 1 で終わる" do
    [nil, ""].each do |files|
      result = sandbox.run_tests("--changed", env: { "GATE_FILES" => files })
      assert_equal 1, result.exit_code
      assert_includes result.stderr, "--changed needs the environment variable GATE_FILES"
    end
  end
end
