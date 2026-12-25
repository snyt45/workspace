#!/opt/homebrew/opt/ruby/bin/ruby
require "etc"
require "fileutils"
require "open3"
require "tmpdir"

TIME_LIMIT = Float(ENV.fetch("RUN_TESTS_TIME_LIMIT", 60))

USAGE = <<~TEXT
  run_tests.rb - run the tests of the repository you are in
  usage: run_tests.rb [--changed | <folder or file>...]

  Runs every *_test.rb of the git repository you are in (tracked and untracked, not ignored;
  files under support/ are helpers, and files under samples/ are fixtures of other tools, not tests), one process per file with the Ruby running
  this script, from the top of the repository, as many at a time as the Mac has cores. Prints in
  file-name order, each file as soon as it and the ones before it are done. Exits 1 when any file fails.
  With folders or files (relative to where you are), runs only the tests under them; one with no test
  under it exits 1 before anything runs.
  --changed runs only the test files listed in the environment variable GATE_FILES (paths from the
  top, one per line; gate check sets it), and every test when a file under support/ is listed.
  A file that runs longer than RUN_TESTS_TIME_LIMIT seconds (default 60) is stopped with everything it
  started, and counts as failed. The whole output of a failed file is saved under the temp folder
  (run_tests-<pid>/<file>.log) and its absolute path is printed; passed files leave nothing.
  On INT or TERM, every test process it started (children and grandchildren) is stopped before it exits.
TEXT

def main
  return puts(USAGE) if ARGV == ["-h"] || ARGV == ["--help"]
  abort "run_tests.rb: usage: run_tests.rb [--changed | <folder or file>...]" unless ARGV == ["--changed"] || ARGV.none? { it.start_with?("-") }

  top, status = Open3.capture2("git", "rev-parse", "--show-toplevel")
  abort "run_tests.rb: not inside a git repository" unless status.success?
  files = chosen_test_files(top.strip, ARGV)
  failed = run_all(files, top.strip).reject(&:last).map(&:first)
  puts "#{files.size} files, #{failed.size} failed"
  exit 1 unless failed.empty?
end

def chosen_test_files(top, args)
  files = test_files(top)
  return changed_test_files(files) if args == ["--changed"]
  return files if args.empty?

  args.flat_map { tests_under(it, files, top) }.uniq.sort
end

def changed_test_files(files)
  changed = ENV.fetch("GATE_FILES", "").lines(chomp: true).reject(&:empty?)
  abort "run_tests.rb: --changed needs the environment variable GATE_FILES (changed files, one per line)" if changed.empty?
  return files if changed.any? { it.split("/")[0...-1].include?("support") }

  files & changed
end

def tests_under(place, files, top)
  wanted = File.expand_path(place)
  found = files.select { "#{File.join(top, it)}/".start_with?("#{wanted}/") }
  abort "run_tests.rb: no test under #{place}" if found.empty?

  found
end

def test_files(top)
  listed, = Open3.capture2("git", "ls-files", "--cached", "--others", "--exclude-standard", "--deduplicate", chdir: top)
  listed.lines(chomp: true).sort.select do |path|
    path.end_with?("_test.rb") && !path.split("/").intersect?(%w[support samples]) && File.file?(File.join(top, path))
  end
end

def run_all(files, top)
  waiting = Queue.new
  files.each_index { waiting << it }
  waiting.close
  stop_everything_on_signal(waiting)
  results = files.map { Queue.new }
  Etc.nprocessors.times { Thread.new { run_waiting_files(waiting, files, results, top) } }
  files.zip(results).map { |file, result| report(file, *result.pop) }
end

def run_waiting_files(waiting, files, results, top)
  while (index = waiting.pop)
    results[index] << run_one(files[index], top)
  end
end

def run_one(file, top)
  reader, writer = IO.pipe
  pid = Process.spawn(RbConfig.ruby, file, chdir: top, [:out, :err] => writer)
  writer.close
  output = +""
  collecting = Thread.new { reader.each_line(nil, 4096) { output << it } }
  waiter = Process.detach(pid)
  finished = waiter.join(TIME_LIMIT)
  stop_all(pid) unless finished
  collecting.join(2)
  return [output.scrub + "timed out after #{'%g' % TIME_LIMIT} s\n", false] unless finished

  [output.scrub, waiter.value.success?]
end

def stop_all(pid)
  stop_descendants(pid)
  kill(pid)
end

def stop_descendants(pid)
  while (children = descendants(pid)).any?
    children.each { kill(it) }
  end
end

def stop_everything_on_signal(waiting)
  signals = Queue.new
  %w[INT TERM].each { |name| Signal.trap(name) { signals << name } }
  Thread.new do
    name = signals.pop
    waiting.clear
    stop_descendants(Process.pid)
    exit!(128 + Signal.list.fetch(name))
  end
end

def descendants(pid)
  table, = Open3.capture2("ps", "-A", "-o", "pid=,ppid=,stat=")
  pairs = table.lines.map(&:split).reject { it[2].start_with?("Z") }.map { it.first(2).map(&:to_i) }
  found = [pid]
  found.each { |parent| pairs.each { |child, ppid| found << child if ppid == parent } }
  found.drop(1)
end

def kill(pid)
  Process.kill("KILL", pid)
rescue Errno::ESRCH
end

def report(file, output, passed)
  puts "#{passed ? 'ok  ' : 'FAIL'}  #{file}"
  unless passed
    puts output.gsub(/^/, "      ")
    puts "      出力の全文: #{save_log(file, output)}"
  end
  [file, passed]
end

def save_log(file, output)
  folder = File.join(Dir.tmpdir, "run_tests-#{Process.pid}")
  FileUtils.mkdir_p(folder)
  path = File.join(File.realpath(folder), "#{file.tr('/', '_')}.log")
  File.write(path, output)
  path
end

main
