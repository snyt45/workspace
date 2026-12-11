#!/usr/bin/ruby
require "open3"

USAGE = <<~TEXT
  usage: run_tests.rb

  Runs every test file of the git repository you are in, one process per file,
  from the top of the repository.

    *_test.rb   runs with /usr/bin/ruby <file>  (files under support/ are helpers, not tests)
    test_*.py   runs with python3 -B <file>

  Files come from git: tracked and untracked ones. Ignored files are left out.
  Exits 0 when all pass, 1 when any file fails or on a wrong argument.
TEXT

def main(args)
  case args
  when ["-h"], ["--help"] then puts USAGE
  when [] then cmd_run
  else raise Failure, "unknown argument: #{args.first}"
  end
end

def cmd_run
  repository = Repository.current
  results = repository.test_files.map { |test_file| run_and_report(repository, test_file) }
  failed = results.reject(&:passed)
  puts "#{results.size} files, #{failed.size} failed"
  exit 1 unless failed.empty?
end

def run_and_report(repository, test_file)
  result = repository.run(test_file)
  if result.passed
    puts "ok    #{test_file.path}"
  else
    puts "FAIL  #{test_file.path}"
    puts result.output.gsub(/^/, "      ")
  end
  result
end

class Failure < StandardError; end

TestResult = Struct.new(:passed, :output)

class TestFile
  attr_reader :path

  def self.test?(path)
    ruby_test?(path) || python_test?(path)
  end

  def self.ruby_test?(path)
    path.end_with?("_test.rb") && !path.split("/").include?("support")
  end

  def self.python_test?(path)
    File.basename(path).match?(/\Atest_.*\.py\z/)
  end

  def initialize(path)
    @path = path
  end

  def command
    if TestFile.ruby_test?(path)
      ["/usr/bin/ruby", path]
    else
      ["python3", "-B", path]
    end
  end
end

class Repository
  def self.current
    top, status = Open3.capture2e("git", "rev-parse", "--show-toplevel")
    raise Failure, "not inside a git repository" unless status.success?
    new(top.strip)
  end

  def initialize(top)
    @top = top
  end

  def test_files
    git_files.select { |path| TestFile.test?(path) }.sort.map { |path| TestFile.new(path) }
  end

  def run(test_file)
    output, status = Open3.capture2e(*test_file.command, chdir: @top)
    TestResult.new(status.success?, output)
  end

  private

  def git_files
    out, status = Open3.capture2("git", "ls-files", "--cached", "--others", "--exclude-standard", "--deduplicate", chdir: @top)
    raise Failure, "git ls-files failed" unless status.success?
    out.lines.map(&:chomp).reject { |path| deleted_but_still_tracked?(path) }
  end

  def deleted_but_still_tracked?(path)
    !File.file?(File.join(@top, path))
  end
end

begin
  main(ARGV)
rescue Failure => e
  warn "run_tests.rb: #{e.message}"
  exit 1
end
