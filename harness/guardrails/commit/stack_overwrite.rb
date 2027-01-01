require_relative "../../tools/lib/repo"
require_relative "../lib/push_range"

module Commit
  class StackOverwrite
    Unreadable = Class.new(StandardError)
    TIMEOUT_SECONDS = 4

    def initialize(action)
      @action = action
      @dir = action.dir
    end

    def question
      return unless @action.kind == :stack_push
      return unless File.directory?(@dir)

      @repo = Repo.at(@dir) or return
      @stack = StackPush.new(@action)
      @remote = @stack.remote
      branches = stack_branches.select { local_branch?(it) }
      return if branches.empty?

      remote = remote_branches(branches)
      return if remote.empty?

      fetch(remote)
      commits = remote.flat_map { overwritten(it) }.uniq
      return if commits.empty?

      overwrite_question(commits)
    rescue Unreadable => e
      unreadable_question(e.message)
    end

    private

    def local_branch?(name) = !@repo.try("rev-parse", "--verify", "--quiet", "refs/heads/#{name}").nil?

    def stack_branches
      @stack.branches
    rescue StackPush::Failed => e
      raise Unreadable, e.message
    end

    def remote_branches(branches)
      refs = branches.map { "refs/heads/#{it}" }
      out, err, status, timed_out = timed_git("ls-remote", "--heads", @remote, *refs)
      raise Unreadable, timed_out_reason("ls-remote") if timed_out
      raise Unreadable, failed_reason("ls-remote", err) unless status&.success?

      out.lines.filter_map { it.split("\t").last&.strip&.delete_prefix("refs/heads/") }
    end

    def fetch(branches)
      refspecs = branches.map { "+refs/heads/#{it}:refs/remotes/#{@remote}/#{it}" }
      _, err, status, timed_out = timed_git("fetch", "--no-tags", "--quiet", "--no-write-fetch-head", @remote, *refspecs)
      raise Unreadable, timed_out_reason("fetch") if timed_out
      raise Unreadable, failed_reason("fetch", err) unless status&.success?
    end

    def timed_out_reason(command) = "git #{command} #{@remote} timed out after #{TIMEOUT_SECONDS}s"
    def failed_reason(command, err) = "git #{command} #{@remote} failed: #{err.to_s.strip}"

    def overwritten(branch)
      local = @repo.try("rev-parse", "--verify", "--quiet", "refs/heads/#{branch}")
      remote = @repo.try("rev-parse", "--verify", "--quiet", "refs/remotes/#{@remote}/#{branch}")
      return [] unless local && remote

      remote_only = @repo.git("rev-list", "#{local}..#{remote}").lines(chomp: true)
      return [] if remote_only.empty?

      seen = reflog_reachable(branch)
      candidates = remote_only - seen
      return [] if candidates.empty?

      cherry_kept = @repo.git("log", "--cherry-pick", "--right-only", "--format=%H", "#{local}...#{remote}").lines(chomp: true)
      candidates & cherry_kept
    end

    def reflog_reachable(branch)
      positions = @repo.try("reflog", "show", "--format=%H", "refs/heads/#{branch}").to_s.lines(chomp: true).uniq
      return [] if positions.empty?

      @repo.git("rev-list", *positions).lines(chomp: true)
    end

    def overwrite_question(commits)
      lines = @repo.git("log", "--no-walk=unsorted", "--format=- %h %an %s", *commits).lines(chomp: true)
      [
        "#{commits.size} commit(s) on #{@remote} are not in your local branches and would be overwritten by this gh stack push:",
        *lines,
        "Fetch them and merge or cherry-pick them into your branches before pushing."
      ].join("\n")
    end

    def unreadable_question(reason)
      "could not check whether this push would overwrite commits on #{@remote || 'the remote'}: #{reason}"
    end

    def timed_git(*args)
      out_r, out_w = IO.pipe
      err_r, err_w = IO.pipe
      pid = Process.spawn("git", *args, chdir: @repo.dir, out: out_w, err: err_w, pgroup: true)
      out_w.close
      err_w.close
      out = Thread.new { out_r.read }
      err = Thread.new { err_r.read }
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + TIMEOUT_SECONDS
      status = nil
      until status
        _, status = Process.wait2(pid, Process::WNOHANG)
        break if status

        if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
          stop(pid, out, err)
          return [nil, nil, nil, true]
        end
        sleep 0.05
      end
      [out.value, err.value, status, false]
    ensure
      [out_r, err_r, out_w, err_w].compact.each { it.close unless it.closed? }
    end

    def stop(pid, out, err)
      Process.kill("KILL", -pid) rescue nil
      Process.wait(pid) rescue nil
      [out, err].each { it.kill; it.join }
    end
  end
end
