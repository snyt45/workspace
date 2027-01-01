require_relative "../lib/failure"
require_relative "say"

module Wt
  class Recipe
    def initialize(repository)
      @file = File.join(repository.main_checkout, ".wt.sh")
    end

    def run(function, worktree)
      return true unless File.exist?(@file)
      Say.announce "running #{function} (log: #{worktree.log_file})"
      succeeded = showing_last_log_line(worktree) { run_in_shell(function, worktree) }
      $stderr.puts(worktree.log_lines.last(5)) unless succeeded
      succeeded
    end

    private

    # 例: sh -ec '. "$0"; …' ~/work/toypo-api/.wt.sh wt_start
    def run_in_shell(function, worktree)
      load_file_then_call_function = '. "$0"; if command -v "$1" > /dev/null; then "$1"; fi'
      # 理由: Ruby の __dir__ はリンクの先（harness/tools/wt）を指すので、リンクの横にある hc-bg が見つからない
      invoked_from = File.dirname(File.expand_path($PROGRAM_NAME))
      path = "#{ENV['PATH']}:#{invoked_from}"
      system({ "PATH" => path }, "sh", "-ec", load_file_then_call_function, @file, function,
             chdir: worktree.path, out: [worktree.log_file, "a"], err: [:child, :out])
    end

    def showing_last_log_line(worktree)
      return yield unless $stderr.tty?
      started_at = Time.now
      drawer = Thread.new { loop { draw_progress(Time.now - started_at, worktree.log_lines.last); sleep 1 } }
      yield
    ensure
      drawer&.kill
      $stderr.print("\r\e[K") if drawer
    end

    # 例: "  12s Installing rails 7.1.3"
    def draw_progress(elapsed, last_line)
      $stderr.print("\r\e[K  #{elapsed.to_i}s #{last_line.to_s.gsub(/[[:cntrl:]]/, '')[0, 60]}")
    end
  end
end
