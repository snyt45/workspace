#!/opt/homebrew/opt/ruby/bin/ruby
require "open3"

USAGE = <<~TEXT
  run_tests.rb - run every test of the repository you are in
  usage: run_tests.rb

  Runs every *_test.rb of the git repository you are in (tracked and untracked, not ignored;
  files under support/ are helpers, not tests), one process per file with the Ruby running
  this script, from the top of the repository. Exits 1 when any file fails.
TEXT

def main
  return puts(USAGE) if ARGV == ["-h"] || ARGV == ["--help"]
  abort "run_tests.rb: usage: run_tests.rb" unless ARGV.empty?

  top, status = Open3.capture2("git", "rev-parse", "--show-toplevel")
  abort "run_tests.rb: not inside a git repository" unless status.success?
  files = test_files(top.strip)
  failed = files.reject { run_and_report(it, top.strip) }
  puts "#{files.size} files, #{failed.size} failed"
  exit 1 unless failed.empty?
end

def test_files(top)
  listed, = Open3.capture2("git", "ls-files", "--cached", "--others", "--exclude-standard", "--deduplicate", chdir: top)
  listed.lines(chomp: true).sort.select do |path|
    path.end_with?("_test.rb") && !path.split("/").include?("support") && File.file?(File.join(top, path))
  end
end

def run_and_report(file, top)
  output, status = Open3.capture2e(RbConfig.ruby, file, chdir: top)
  puts "#{status.success? ? 'ok  ' : 'FAIL'}  #{file}"
  puts output.gsub(/^/, "      ") unless status.success?
  status.success?
end

main
