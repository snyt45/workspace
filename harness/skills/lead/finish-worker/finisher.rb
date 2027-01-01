require "open3"
require_relative "../../../tools/gate/dotgate"
require_relative "../../../tools/gate/records"
require_relative "../../../tools/gate/work"
require_relative "../../../tools/lib/failure"
require_relative "../../../tools/lib/hc"
require_relative "../../../tools/lib/plan_list_format"
require_relative "../../../tools/lib/repo"
require_relative "../../../tools/lib/worktree_list"
require_relative "../close-worker/closer"
require_relative "../close-worker/folder"

module FinishWorker
  class Finisher
    PLAN_NUMBER = /\A\d+-\d+[A-Za-z]?\z/
    WAIT_SECONDS = 300
    POLL_SECONDS = 5
    NEXT_MESSAGE = "前の作業はコミットしました。次の計画: %s。gate は開いています。計画を読んで、計画どおりに直し、gate check まで通して報告してください。"

    def initialize(query, own_terminal:, next_plan: nil)
      @query, @own_terminal, @next_plan = query, own_terminal, next_plan
      @closer = CloseWorker::Closer.new(query, own_terminal:)
    end

    def call
      worker = @closer.resolve
      next_path, next_number = prepare_next
      raise Failure, "#{worker.label}'s folder is gone: #{worker.folder}" unless File.directory?(worker.folder)
      @repo = Repo.new(worker.folder)
      @main = main_checkout
      @common_dir = @repo.common_dir
      @gate_log = File.join(@common_dir, "gate")
      @merge_log = Gate::Records.at(@common_dir).merge_log
      commit(worker)
      next_path ? hand_over(worker, next_path, next_number) : after_commit(worker)
    end

    private

    def prepare_next
      return unless @next_plan
      path = File.expand_path(@next_plan)
      raise Failure, "no such plan: #{path}" unless File.file?(path)
      number = PlanListFormat.number_in(path)
      raise Failure, "plan file name has no plan number: #{path}" unless number&.match?(PLAN_NUMBER)
      [path, number]
    end

    def main_checkout
      entry = WorktreeList.parse(@repo.git("worktree", "list", "--porcelain")).first
      raise Failure, "no main checkout in #{@repo.dir}" unless entry
      entry.path
    end

    def commit(worker)
      work = Gate::Work.new(worker.folder)
      return unless work.open?
      raise Failure, "gate is open for another plan: #{work.plan.title} (#{work.plan_file})" unless @closer.open_plan(worker.folder)
      out, err, ok = gate(worker.folder, "ok")
      raise Failure, failure("gate ok failed; the worker is not closed", messages(out, err), @gate_log) unless ok
      text = messages(out, err)
      puts text unless text.empty?
    end

    def after_commit(worker)
      if Gate::Dotgate.new(@main).before_push_steps.empty?
        puts "stopped after commit: no push.before in #{@main}/.gate; nothing was merged and the worker is left open"
        return
      end
      return @closer.call if CloseWorker::Folder.new(worker.folder).main?
      merge
      wait_then_close(worker)
    end

    def merge
      branch = @repo.branch
      out, err, ok = gate(@main, "merge", branch)
      merged = out.lines(chomp: true).find { it.start_with?("merged:") }
      raise Failure, failure("merge failed; the worker is not closed", messages(out, err), @merge_log) unless ok && merged
      warnings = err.lines(chomp: true).reject { it.start_with?("progress ") }
      text = [out.rstrip, *warnings].reject(&:empty?).join("\n")
      puts text unless text.empty?
    end

    def wait_then_close(worker)
      return @closer.call unless running?
      return @closer.call if wait_until_stopped
      raise Failure, "#{worker.label} is still working after #{WAIT_SECONDS} seconds; the worker is not closed"
    end

    def running?
      CloseWorker::Finder.new(@query, own_terminal: @own_terminal).call.running?
    end

    def wait_until_stopped
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + WAIT_SECONDS
      loop do
        return true unless running?
        return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
        sleep POLL_SECONDS
      end
    end

    def hand_over(worker, path, number)
      out, err, ok = gate(worker.folder, "plan", path)
      raise Failure, failure("gate plan failed; nothing was sent to the worker", messages(out, err)) unless ok
      out, err, ok = gate(worker.folder, "start", path)
      raise Failure, failure("gate start failed; nothing was sent to the worker", messages(out, err)) unless ok
      Hc.call("label", worker.address, "task=#{number}")
      Hc.call("send", worker.address, NEXT_MESSAGE % path)
      puts "next: #{path} (task=#{number})"
    end

    def gate(folder, *args)
      out, err, status = Open3.capture3("gate", *args, chdir: folder)
      [out.force_encoding(Encoding::UTF_8).scrub, err.force_encoding(Encoding::UTF_8).scrub, status.success?]
    rescue SystemCallError => e
      ["", e.message, false]
    end

    def messages(out, err) = [err, out].map(&:rstrip).reject(&:empty?).join("\n")

    def failure(title, output, log = nil)
      lines = [title, output]
      lines << "log: #{log}" if log && !output.include?(log)
      lines.reject(&:empty?).join("\n")
    end
  end
end
