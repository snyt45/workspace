require "json"
require "fileutils"
require_relative "failure"
require_relative "say"
require_relative "herdr"
require_relative "port"
require_relative "recipe"

module Wt
  class Commands
    def initialize(repository)
      @repository = repository
    end

    def new_worktree(branch)
      worktree = @repository.choose_place_for(branch)
      Say.announce "creating worktree: #{worktree.path}"
      @repository.create(worktree)
      recipe = Recipe.new(@repository)
      unless recipe.run("wt_prepare", worktree) && recipe.run("wt_start", worktree)
        raise Failure, "setup failed; the worktree is kept (remove it with: wt rm -f #{branch}). full log: #{worktree.log_file}"
      end
      Herdr.open_space(branch, worktree.path)
      puts JSON.pretty_generate(@repository.describe(worktree))
    end

    def remove_worktree(branch, force:)
      worktree = @repository.worktree_of(branch) || raise(Failure, "no worktree for branch #{branch}")
      if !force && worktree.uncommitted_changes?
        raise Failure, "there are uncommitted changes; to discard them and remove: wt rm -f #{branch}"
      end
      recipe = Recipe.new(@repository)
      %w[wt_stop wt_cleanup].each do |function|
        next if recipe.run(function, worktree) || force
        raise Failure, "#{function} failed; the worktree is kept (remove it anyway with: wt rm -f #{branch}). full log: #{worktree.log_file}"
      end
      Say.announce "removing worktree: #{worktree.path}"
      @repository.remove(worktree, force:)
      Herdr.close_spaces_of(worktree.path)
      @repository.delete_branch(branch, force:)
    end

    def run_recipe(action, checkout)
      unless Recipe.new(@repository).run("wt_#{action}", checkout)
        raise Failure, "wt_#{action} failed. full log: #{checkout.log_file}"
      end
      puts JSON.pretty_generate(@repository.describe(checkout)) if action == "start"
    end

    def list
      listed = @repository.checkouts.map { @repository.describe(it).merge(it.server_state) }
      puts JSON.pretty_generate(listed)
    end

    def print_path(branch) = puts(@repository.checkout_of(branch).path)

    def copy_from_main(paths)
      worktree = @repository.current_worktree
      paths.each do |path|
        source = File.join(@repository.main_checkout, path)
        next Say.announce("skipped #{path}: not in the main checkout") unless File.exist?(source)
        copy_with_clones(source, File.join(worktree.path, path))
      end
    end

    def free_port(first_port)
      # 理由: 自分の前のポートを飛ばすと、起動し直すたびにポートが変わる
      current = @repository.current_checkout.path
      taken = @repository.checkouts.reject { it.path == current }.flat_map(&:local_ports)
      puts((first_port..65535).find { !taken.include?(it) && !Port.listening?(it) })
    end

    private

    def copy_with_clones(source, destination)
      FileUtils.mkdir_p(File.dirname(destination))
      system("cp", "-cR", source, "#{File.dirname(destination)}/") || raise(Failure, "could not copy #{source}")
    end
  end
end
