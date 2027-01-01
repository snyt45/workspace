require "fileutils"
require_relative "../lib/worktree_list"
require_relative "../lib/failure"
require_relative "say"
require_relative "git"
require_relative "worktree"

module Wt
  class Repository < Data.define(:main_checkout)
    def self.locate
      git_common_dir = Git.output(Dir.pwd, "rev-parse", "--path-format=absolute", "--git-common-dir")
      raise Failure, "run this inside a git repository" unless git_common_dir
      new(File.dirname(git_common_dir))
    end

    def worktrees
      WorktreeList.parse(Git.output(main_checkout, "worktree", "list", "--porcelain"))
                  .map { Worktree.new(it.path, it.branch) }
                  .select { it.branch && it.path != main_checkout }
    end

    def worktree_of(branch) = worktrees.find { it.branch == branch }
    def main = Worktree.new(main_checkout, Git.output(main_checkout, "branch", "--show-current"))
    def checkouts = [main, *worktrees]
    def main?(checkout) = checkout.path == main_checkout

    def describe(checkout)
      fixed = { "branch" => checkout.branch, "path" => checkout.path }
      fixed["main"] = true if main?(checkout)
      fixed.merge("wt_log" => checkout.log_file, **checkout.info)
    end

    def checkout_of(branch)
      return main if branch == main.branch
      worktree_of(branch) || raise(Failure, "no worktree for branch #{branch} (list them with: wt ls)")
    end

    def current_checkout
      path = Git.output(Dir.pwd, "rev-parse", "--show-toplevel")
      Worktree.new(path, Git.output(path, "branch", "--show-current"))
    end

    def current_worktree
      checkout = current_checkout
      raise Failure, "run this inside a worktree other than the main checkout" if main?(checkout)
      checkout
    end

    def url_name_of(checkout) = main?(checkout) ? "main" : checkout.url_name

    def choose_place_for(branch)
      existing = worktree_of(branch)
      raise Failure, "branch #{branch} already has a worktree: #{existing.path}" if existing
      path = File.join(File.dirname(main_checkout), "worktrees", File.basename(main_checkout), Worktree.folder_name_for(branch))
      raise Failure, "#{path} already exists (a leftover folder, or another branch with the same folder name as #{branch})" if File.exist?(path)
      Worktree.new(path, branch)
    end

    def create(worktree)
      FileUtils.mkdir_p(File.dirname(worktree.path))
      if branch_exists?(worktree.branch)
        Git.run(main_checkout, "worktree", "add", worktree.path, worktree.branch)
      else
        # 理由: --no-track が無いと、git は派生元を push 先にする
        Git.run(main_checkout, "worktree", "add", "--no-track", "-b", worktree.branch, worktree.path, default_base)
      end
    end

    def remove(worktree, force:)
      Git.run(main_checkout, "worktree", "remove", *(force ? ["--force"] : []), worktree.path)
    end

    def delete_branch(branch, force:)
      if force || commits_exist_elsewhere?(branch)
        Git.run(main_checkout, "branch", "-D", branch)
      else
        Say.announce "kept branch #{branch}: it has commits that exist nowhere else (delete it with: git branch -D #{branch})"
      end
    end

    private

    def default_base
      remote = Git.output(main_checkout, "symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD")
      return "HEAD" unless remote
      local = remote.delete_prefix("origin/")
      return remote unless branch_exists?(local)
      return local if contains?(local, remote) && !contains?(remote, local)
      Say.announce "#{local} and #{remote} each have commits the other lacks: starting from #{remote}" unless contains?(local, remote) || contains?(remote, local)
      remote
    end

    def contains?(descendant, ancestor) = !Git.output(main_checkout, "merge-base", "--is-ancestor", ancestor, descendant).nil?

    def branch_exists?(branch) = !Git.output(main_checkout, "show-ref", "--verify", "--quiet", "refs/heads/#{branch}").nil?

    def commits_exist_elsewhere?(branch)
      refs = Git.output(main_checkout, "for-each-ref", "--contains", "refs/heads/#{branch}",
                        "--format=%(refname)", "refs/heads", "refs/remotes").to_s.lines.map(&:chomp)
      (refs - ["refs/heads/#{branch}"]).any?
    end
  end
end
