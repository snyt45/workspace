require "open3"
require_relative "../../tools/gate/dotgate"
require_relative "../../tools/gate/records"
require_relative "../../tools/lib/repo"
require_relative "../lib/git_command"
require_relative "../lib/push"
require_relative "../lib/push_range"

module Commit
  class ApprovedPush
    Unreadable = Class.new(StandardError)
    COMMITS_SHOWN = 10

    def initialize(action)
      @action = action
      @dir = action.dir
    end

    def question
      return unreadable_question("could not read the directory #{@dir}") unless File.directory?(@dir)

      @repo = Repo.at(@dir)
      return unreadable_question("not a git repository: #{@dir}") unless @repo
      return unless before_push_allowed?

      range = sending_range
      return unless range

      commits = sent_commits(range)
      return if commits.empty?
      return if gate_records.empty?

      mismatched = commits.reject { |commit| approved?(commit, approved_patch_ids) }
      mismatched.empty? ? nil : mismatch_question(mismatched)
    rescue Unreadable => e
      unreadable_question(e.message)
    end

    private

    def commit_lines(commits)
      hidden = commits.drop(COMMITS_SHOWN).size
      commits.first(COMMITS_SHOWN).map { "- #{it}" } + (hidden.zero? ? [] : ["and #{hidden} more"])
    end

    def before_push_allowed?
      Gate::Dotgate.new(main_worktree).before_push_steps.empty?
    rescue Gate::Failed => e
      raise Unreadable, "could not read #{Gate::Dotgate::NAME} in #{main_worktree}: #{e.message}"
    end

    def main_worktree
      File.dirname(@repo.common_dir)
    end

    def sending_range
      return PushRange.new(@action).range unless @action.kind == :push

      push = Push.new(@action)
      return push.range if push.destinations.any? { |source, _| !source.empty? }
      return unless push.tags? && !@repo.try("tag", "--list").to_s.strip.empty?

      push.range_for(["--tags"])
    end

    def sent_commits(range)
      @repo.git("log", "--format=%h %s", *range).lines(chomp: true).reject(&:empty?)
    rescue Repo::Failed => e
      raise Unreadable, "could not list commits to push: #{e.reason}"
    end

    def gate_records
      @gate_records ||= begin
        errors = []
        records = Gate::Records.at(@repo.common_dir).readable { |where, message| errors << "#{where}: #{message}" }
        raise Unreadable, "could not read gate records: #{errors.join('; ')}" unless errors.empty?

        records
      end
    end

    def approved_patch_ids
      @approved_patch_ids ||= gate_records.select { it["outcome"] == "ok" }
                                          .filter_map { |record| record_patch_id(record) }
                                          .reject(&:empty?)
    end

    def record_patch_id(record)
      attempt = Array(record["attempts"]).last
      if attempt && attempt["head"] && attempt["tree"]
        id = patch_id("diff", attempt["head"], attempt["tree"])
        return id if id
      end

      patch_id("show", record["commit"]) if record["commit"]
    end

    def approved?(commit, ok_ids)
      id = patch_id("show", commit.split(" ", 2).first)
      raise Unreadable, "could not get the patch-id of #{commit}" unless id

      !id.empty? && ok_ids.include?(id)
    end

    def patch_id(*diff_args)
      diff, _, diff_status = Open3.capture3("git", *diff_args, chdir: @repo.dir, binmode: true)
      return unless diff_status.success?

      out, _, patch_status = Open3.capture3("git", "patch-id", "--stable", stdin_data: diff, chdir: @repo.dir, binmode: true)
      out.split.first.to_s if patch_status.success?
    end

    def mismatch_question(commits)
      [
        "#{commits.size} commit(s) in this push do not match gate ok:",
        *commit_lines(commits),
        "These commits did not pass gate ok, or their content changed after gate ok."
      ].join("\n")
    end

    def unreadable_question(reason)
      "could not check whether this push matches gate ok: #{reason}"
    end
  end
end
