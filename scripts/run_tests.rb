#!/usr/bin/ruby
require "open3"

USAGE = <<~TEXT
  run_tests.rb - run every test of the repository you are in
  usage: run_tests.rb

  Runs every test file of the git repository you are in (tracked and untracked, not ignored),
  one process per file, from the top of the repository. Exits 1 when any file fails.
    *_test.rb   /usr/bin/ruby <file>   (files under support/ are helpers, not tests)
    test_*.py   python3 -B <file>
TEXT

def main
  return puts(USAGE) if ARGV == ["-h"] || ARGV == ["--help"]
  abort "run_tests.rb: usage: run_tests.rb" unless ARGV.empty?

  top, status = Open3.capture2("git", "rev-parse", "--show-toplevel")
  abort "run_tests.rb: not inside a git repository" unless status.success?
  files = test_files(top.strip)
  failed = files.reject { |file| run_and_report(file, top.strip) }
  puts "#{files.size} files, #{failed.size} failed"
  exit 1 unless failed.empty?
end

def test_files(top)
  listed, = Open3.capture2("git", "ls-files", "--cached", "--others", "--exclude-standard", "--deduplicate", chdir: top)
  listed.lines.map(&:chomp).sort.select do |path|
    File.file?(File.join(top, path)) && (ruby_test?(path) || File.basename(path).match?(/\Atest_.*\.py\z/))
  end
end

def ruby_test?(path)
  path.end_with?("_test.rb") && !path.split("/").include?("support")
end

def run_and_report(file, top)
  command = ruby_test?(file) ? ["/usr/bin/ruby", file] : ["python3", "-B", file]
  output, status = Open3.capture2e(*command, chdir: top)
  puts "#{status.success? ? 'ok  ' : 'FAIL'}  #{file}"
  puts output.gsub(/^/, "      ") unless status.success?
  status.success?
end

main
