require "json"
require "time"
require_relative "../lib/repo"
require_relative "../lib/worktree_list"
require_relative "../gate/work"
require_relative "skip"
require_relative "stage"

module Progress
  Work = Data.define(:folder, :stage, :plan_number, :title, :purpose, :at) do
    def active? = stage.between?(BUILDING, APPROVED)
  end

  class Works
    OpenGate = Data.define(:plan_file, :text, :passed)

    def initialize(repo, plans)
      @repo = repo
      @plans = plans
    end

    def call
      out = Repo.at(@repo)&.try("worktree", "list", "--porcelain")
      raise "git worktree list failed in #{@repo}" unless out
      entries = WorktreeList.parse(out)
      main = entries.first.path
      @main_repo = Repo.at(main)
      raise "no main branch in #{main}" unless @main_repo&.try("rev-parse", "main")
      common = @main_repo.try("rev-parse", "--path-format=absolute", "--git-common-dir")
      @shared = common && !common.empty? ? read_records(File.join(common, "gate", "log.jsonl")) : []
      entries.drop(1).filter_map { work_or_skip(it) }
    end

    private

    def work_or_skip(entry)
      read_work(entry.path, entry.branch)
    rescue StandardError => e
      Progress.skip(entry.path, e.message)
    end

    def read_work(path, branch)
      repo = Repo.at(path)
      git_dir = repo&.try("rev-parse", "--absolute-git-dir")
      return Progress.skip(path, "not a git worktree") if git_dir.to_s.empty?
      gate = read_gate(path, File.join(git_dir, "gate.json"))
      return nil if gate == :bad
      records = read_records(File.join(git_dir, "gate", "log.jsonl")) + @shared.select { owned_by?(it, branch, path) }
      log = records.reverse_each.find { it["outcome"] == "ok" }
      head = repo.try("rev-parse", "HEAD")
      stage = stage_of(gate, log, git_dir, head)
      number, title, purpose = plan_of(gate, log)
      Work.new(folder: File.basename(path), stage:, plan_number: number, title:, purpose:, at: last_time(log, repo, head))
    end

    def stage_of(gate, log, git_dir, head)
      ahead = head ? @main_repo.try("rev-list", "--count", "main..#{head}").to_i : 0
      return gate.passed ? READY : BUILDING if gate
      return 0 unless log
      ahead > 0 || File.exist?(File.join(git_dir, "rebase-merge")) ? APPROVED : MERGED
    end

    def read_gate(folder, file)
      work = Gate::Work.new(folder)
      OpenGate.new(plan_file: work.plan_file, text: work.plan.text, passed: work.passed?) if work.open?
    rescue StandardError => e
      Progress.skip(file, e.message)
      :bad
    end

    def read_records(path)
      return [] unless File.file?(path)
      lines = File.readlines(path, chomp: true, encoding: "UTF-8").reject(&:empty?)
      lines.each_with_index.filter_map do |line, index|
        record = JSON.parse(line)
        record if record.is_a?(Hash)
      rescue StandardError => e
        Progress.skip("#{path}:#{index + 1}", e.message)
      end
    rescue StandardError => e
      Progress.skip(path, e.message)
      []
    end

    def owned_by?(record, branch, path)
      recorded = record["branch"]
      return true if recorded.is_a?(String) && !recorded.empty? && recorded == branch
      worktree = record["worktree"]
      worktree.is_a?(String) && !worktree.empty? && same_path?(worktree, path)
    end

    def same_path?(a, b)
      File.realpath(a) == File.realpath(b)
    rescue SystemCallError
      File.expand_path(a) == File.expand_path(b)
    end

    def plan_of(gate, log)
      file = gate&.plan_file
      file = nil unless file.is_a?(String)
      text = gate&.text
      text = log["plan"] if text.to_s.empty? && log
      plan = @plans.read(file || "gate plan") { text } if text.is_a?(String) && !text.empty?
      title = plan&.title.to_s
      number = file && @plans.number_in(file)
      number ||= @plans.number_titled(title) unless title.empty?
      [number, title, plan&.purpose.to_s]
    end

    def last_time(log, repo, head)
      times = []
      if log && log["time"].is_a?(String)
        begin
          times << Time.iso8601(log["time"]).to_f
        rescue StandardError
        end
      end
      if head
        ct = repo.try("log", "-1", "--format=%ct", head)
        times << ct.to_i if ct && ct.match?(/\A\d+\z/)
      end
      latest = times.max
      latest && Time.at(latest).iso8601
    end
  end
end
