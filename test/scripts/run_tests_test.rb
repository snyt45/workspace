require "minitest/autorun"
require_relative "../support/run_tests_sandbox"

describe "run_tests.rb" do
  let(:sandbox) { RunTestsSandbox.new }
  after { sandbox.cleanup }

  it "どの深さの *_test.rb も走らせ、全部通れば 0 で終わる。ほかの名前のファイルは走らせない" do
    sandbox.passing_test("a/one_test.rb")
    sandbox.passing_test("b/c/two_test.rb")
    sandbox.failing_test("b/test_three.rb")
    result = sandbox.run_tests
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "ok    a/one_test.rb"
    assert_includes result.stdout, "ok    b/c/two_test.rb"
    assert_includes result.stdout, "2 files, 0 failed"
  end

  it "落ちたファイルは FAIL とその出力を出し、1 で終わる" do
    sandbox.passing_test("good_test.rb")
    sandbox.failing_test("bad_test.rb")
    result = sandbox.run_tests
    assert_equal 1, result.exit_code
    assert_includes result.stdout, "FAIL  bad_test.rb"
    assert_includes result.stdout, "      broken here"
    assert_includes result.stdout, "2 files, 1 failed"
  end

  it "samples/ の下のファイルは、ほかの道具の見本なので、テストとして走らせない" do
    sandbox.passing_test("a_test.rb")
    sandbox.failing_test("tools/samples/loans/before/test/loan_test.rb")
    result = sandbox.run_tests
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "1 files, 0 failed"
  end

  it "support/ の下のファイルはテストとして走らせない" do
    sandbox.failing_test("test/support/helper_test.rb")
    sandbox.passing_test("test/real_test.rb")
    result = sandbox.run_tests
    assert_equal 0, result.exit_code, result.output
    refute_includes result.stdout, "helper_test.rb"
  end

  it "git が無視するファイルは走らせない" do
    sandbox.gitignore("ignored_test.rb")
    sandbox.failing_test("ignored_test.rb")
    result = sandbox.run_tests
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "0 files, 0 failed"
  end

  it "どのフォルダで打っても、各テストをリポジトリのトップで走らせる" do
    sandbox.test_passing_only_at_the_top("deep/dir/where_test.rb")
    result = sandbox.run_tests(from: "deep/dir")
    assert_equal 0, result.exit_code, result.output
  end

  it "前のファイルより先に終わっても、名前の順に出す" do
    sandbox.waiting_test("a_test.rb", signal: "a_up", wait_for: "z_up")
    sandbox.passing_test("z_test.rb")
    sandbox.waiting_test("m_test.rb", signal: "z_up", wait_for: "a_up")
    result = sandbox.run_tests
    assert_equal 0, result.exit_code, result.output
    assert_operator result.stdout.index("a_test.rb"), :<, result.stdout.index("m_test.rb")
    assert_operator result.stdout.index("m_test.rb"), :<, result.stdout.index("z_test.rb")
  end

  it "ファイルを同時に走らせる（互いを待つ2つが、両方通る）" do
    sandbox.waiting_test("a_test.rb", signal: "a_up", wait_for: "b_up")
    sandbox.waiting_test("b_test.rb", signal: "b_up", wait_for: "a_up")
    result = sandbox.run_tests
    assert_equal 0, result.exit_code, result.output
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

  it "落ちたファイルの出力は全部ファイルに残し、その絶対パスを出す。通ったファイルは残さない" do
    sandbox.passing_test("good_test.rb")
    sandbox.failing_test("bad_test.rb")
    result = sandbox.run_tests
    logs = result.stdout.scan(%r{^\s*出力の全文: (/\S+)$}).flatten
    assert_equal 1, logs.size, result.stdout
    assert_equal "broken here\n", File.read(logs.first)
    assert_operator result.stdout.index("FAIL  bad_test.rb"), :<, result.stdout.index(logs.first)
    assert_equal logs, sandbox.run_tests_logs
  end

  it "全部通れば、出力のファイルは作らない" do
    sandbox.passing_test("good_test.rb")
    result = sandbox.run_tests
    assert_equal 0, result.exit_code, result.output
    refute_includes result.stdout, "出力の全文"
    assert_empty sandbox.run_tests_logs
  end

  %w[INT TERM].each do |signal|
    it "#{signal} で止められたら、走らせているテストの子と孫も残さない" do
      sandbox.hanging_test("a_hang_test.rb", child_pid_file: sandbox.path("child.pid"))
      stopped = sandbox.stop_run_tests_with(signal, after_file: sandbox.path("child.pid"))
      child = File.read(sandbox.path("child.pid")).to_i
      assert_operator child, :>, 0
      refute_equal 0, stopped.exit_code
      50.times { break unless (Process.kill(0, child) rescue false); sleep 0.1 }
      assert_raises(Errno::ESRCH) { Process.kill(0, child) }
    end
  end

  it "--help で使い方を出し、知らない引数は道具の名前つきの文で 1 で終わる" do
    assert_includes sandbox.run_tests("--help").stdout, "usage: run_tests.rb"
    result = sandbox.run_tests("--what")
    assert_equal 1, result.exit_code
    assert_equal "run_tests.rb: usage: run_tests.rb [--changed | <folder or file>...]\n", result.stderr
  end

  it "フォルダかファイルを渡すと、その下のテストだけを、打った場所からの相対で選んで走らせる" do
    sandbox.passing_test("test/a/one_test.rb")
    sandbox.passing_test("test/b_test.rb")
    sandbox.failing_test("test/ab/two_test.rb")
    result = sandbox.run_tests("a", "b_test.rb", "a/one_test.rb", from: "test")
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "ok    test/a/one_test.rb"
    assert_includes result.stdout, "ok    test/b_test.rb"
    assert_includes result.stdout, "2 files, 0 failed"
  end

  it "渡した場所の1つにテストが無ければ、何も走らせず、場所の名前を出して 1 で終わる" do
    sandbox.passing_test("test/a_test.rb")
    result = sandbox.run_tests("test", "nowhere")
    assert_equal 1, result.exit_code
    assert_equal "", result.stdout
    assert_equal "run_tests.rb: no test under nowhere\n", result.stderr
  end

  it "--changed は、GATE_FILES に並んだテストだけを走らせる。テストが1本も無ければ、0本で 0 で終わる" do
    sandbox.passing_test("test/a_test.rb")
    sandbox.failing_test("test/b_test.rb")
    result = sandbox.run_tests("--changed", env: { "GATE_FILES" => "test/a_test.rb\nREADME.md\n" })
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "ok    test/a_test.rb"
    assert_includes result.stdout, "1 files, 0 failed"
    deleted = sandbox.run_tests("--changed", env: { "GATE_FILES" => "test/gone_test.rb\n" })
    assert_equal 0, deleted.exit_code, deleted.output
    assert_includes deleted.stdout, "0 files, 0 failed"
  end

  it "--changed は、support/ の下が変わっていれば、全部のテストを走らせる" do
    sandbox.passing_test("test/a_test.rb")
    sandbox.passing_test("test/b_test.rb")
    result = sandbox.run_tests("--changed", env: { "GATE_FILES" => "test/support/helper.rb\n" })
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "2 files, 0 failed"
  end

  it "--changed は、GATE_FILES が無いか空なら、理由を出して 1 で終わる" do
    [nil, ""].each do |files|
      result = sandbox.run_tests("--changed", env: { "GATE_FILES" => files })
      assert_equal 1, result.exit_code
      assert_includes result.stderr, "--changed needs the environment variable GATE_FILES"
    end
  end
end
