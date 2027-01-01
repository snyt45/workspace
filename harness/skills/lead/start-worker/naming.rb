require "open3"
require_relative "../../../tools/lib/failure"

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
      name_terminal(name, @own_terminal, pane, after_failure: "Nothing was started")
      warn "start-worker: named the lead #{name}"
    end

    def name_worker(name, terminal, pane) = name_terminal(name, terminal, pane, after_failure: "#{terminal} (#{pane}) is left running")

    def label_worker(terminal, pane, **labels)
      labels.compact.each do |key, value|
        raise Failure, "could not label #{terminal} (#{pane}) #{key}=#{value}. It is left running" unless label(terminal, key, value)
      end
    end

    private

    def label(terminal, key, value) = system("hc", "label", terminal, "#{key}=#{value}", out: File::NULL)

    def name_terminal(name, terminal, pane, after_failure:)
      renamed, labeled = @herdr.rename_pane(name, pane), label(terminal, "name", name)
      return if renamed && labeled
      problem = if renamed then "named #{name} with pane.rename only (hc label failed)"
                elsif labeled then "named #{name} with hc label only (pane.rename failed)"
                else "could not name #{name} (pane.rename and hc label both failed)"
                end
      raise Failure, "#{problem}. #{after_failure}"
    end
  end
end
