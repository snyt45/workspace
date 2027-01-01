require_relative "../../../tools/gate/work"
require_relative "../../../tools/lib/hc"
require_relative "../../../tools/lib/plan_list_format"
require_relative "../../../tools/lib/failure"
require_relative "folder"
require_relative "worker"

module CloseWorker
  class Closer
    def initialize(query, own_terminal:)
      @query, @own_terminal = query, own_terminal
    end

    def resolve
      @worker = Finder.new(@query, own_terminal: @own_terminal).call
      raise Failure, "#{@worker.label} is not your worker (lead=#{@worker.lead || '-'})" unless @worker.lead == @own_terminal
      raise Failure, no_folder_label if @worker.folder.to_s.empty?
      raise Failure, bad_folder_label unless @worker.folder.start_with?("/")
      @worker
    end

    def call
      resolve
      raise Failure, "#{@worker.label} is still working (#{@worker.status})" if @worker.running?
      folder = Folder.new(@worker.folder)
      return finish("folder is gone, cleaned up after merge") if folder.missing?
      open = open_plan(folder.path)
      raise Failure, "gate is open: #{open}" if open
      folder.main? ? report_main_changes(folder) : refuse_leftovers(folder)
      finish
    end

    def open_plan(path)
      work = Gate::Work.new(path)
      return unless work.open? && @worker.task && PlanListFormat.number_in(work.plan_file) == @worker.task
      "#{work.plan.title} (#{work.plan_file})"
    end

    private

    def no_folder_label
      "#{@worker.label} has no folder label; cannot check its folder (#{label_hint})"
    end

    def bad_folder_label
      "#{@worker.label} has a folder label that is not an absolute path: #{@worker.folder} (#{label_hint})"
    end

    def label_hint
      "set the absolute path with: hc label #{@worker.address} folder=<absolute path>"
    end

    def report_main_changes(folder)
      changes = folder.uncommitted
      return if changes.empty?
      puts "uncommitted changes in #{folder.path}:", changes
    end

    def refuse_leftovers(folder)
      changes, commits = folder.uncommitted, folder.commits
      return if changes.empty? && commits.empty?
      lines = ["#{@worker.label} is not closed; things left in #{folder.path}:"]
      lines += ["uncommitted changes:", *changes] unless changes.empty?
      lines += ["commits not in main or remote:", *commits] unless commits.empty?
      raise Failure, lines.join("\n")
    end

    def finish(note = nil)
      Hc.call("kill", @worker.address) if @worker.state == "live"
      Hc.call("rm", @worker.address)
      puts(note ? "closed: #{@worker.name} (#{note})" : "closed: #{@worker.name}")
    end
  end
end
