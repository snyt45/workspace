require "open3"
require_relative "failure"

module StartWorker
  class Naming
    PICK_NAME = File.expand_path("../scripts/pick_name.rb", __dir__)

    def initialize(own_terminal, herdr)
      @own_terminal = own_terminal
      @herdr = herdr
    end

    def free_name(role)
      name, error, status = Open3.capture3(PICK_NAME, role)
      raise Failure, "no free #{role} name" if status.exitstatus == 1 && error.empty?
      raise Failure, "pick_name failed: #{error.strip}" unless status.success?
      name.strip
    end

    def name_lead(name, pane)
      failed = name_terminal(name, @own_terminal, pane)
      raise Failure, "#{report(name, failed)}. Nothing was started" unless failed.empty?
      warn "start-worker: named the lead #{name}"
    end

    def name_worker(name, terminal, pane)
      failed = name_terminal(name, terminal, pane)
      raise Failure, "#{report(name, failed)}. #{terminal} (#{pane}) is left running" unless failed.empty?
    end

    def label_agent(agent, terminal, pane) = label("agent", agent, terminal, pane)

    def label_worktree(worktree, terminal, pane) = label("worktree", worktree, terminal, pane)

    def label_task(task, terminal, pane) = label("task", task, terminal, pane)

    private

    def label(key, value, terminal, pane)
      raise Failure, "could not label #{terminal} (#{pane}) #{key}=#{value}. It is left running" unless system("hc", "label", terminal, "#{key}=#{value}", out: File::NULL)
    end

    def name_terminal(name, terminal, pane)
      failed = []
      failed << "pane.rename" unless @herdr.rename_pane(name, pane)
      failed << "hc label" unless system("hc", "label", terminal, "name=#{name}", out: File::NULL)
      failed
    end

    def report(name, failed)
      return "could not name #{name} (pane.rename and hc label both failed)" if failed.size == 2
      "named #{name} with #{failed.first == 'pane.rename' ? 'hc label' : 'pane.rename'} only (#{failed.first} failed)"
    end
  end
end
