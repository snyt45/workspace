require "json"
require_relative "agent_choice"
require_relative "failure"
require_relative "herdr"
require_relative "naming"
require_relative "rules"
require_relative "shell"
require_relative "waiter"

module StartWorker
  class Starter
    MAX_WORKERS = 6

    def initialize(options, own_terminal:)
      @options = options
      @own_terminal = own_terminal
      @herdr = Herdr.new(own_terminal)
      @naming = Naming.new(own_terminal, @herdr)
      @rules = Rules.new(own_terminal:, separate: options.separate, folder: options.folder)
    end

    def call
      raise Failure, "not inside herdr (HC_TERMINAL_ID is not set)" if @own_terminal.empty?
      folder = existing_folder
      task = task_from_stdin
      space, own_pane = @herdr.find_own_space
      workers = workers_with_room(space)
      worker_name = @naming.free_name("worker")
      lead = lead_name_or_new(own_pane)
      choice = AgentChoice.new(@own_terminal).call(workers)
      prompt = "#{@rules.text(lead:)}\n#{task}"
      terminal, pane = @herdr.start(space, workers, command_for(choice.agent, folder, prompt, worker_name))
      @naming.name_worker(worker_name, terminal, pane)
      @naming.label_agent(choice.agent, terminal, pane)
      @naming.label_worktree(File.basename(folder), terminal, pane)
      @naming.label_task(@options.task, terminal, pane) if @options.task
      Waiter.new(terminal, pane).call
      puts "name: #{worker_name}", "terminal: #{terminal}", "pane: #{pane}", "task: delivered", choice.line
    end

    private

    def existing_folder
      folder = File.expand_path(@options.folder)
      raise Failure, "no such folder: #{folder}" unless File.directory?(folder)
      folder
    end

    def task_from_stdin
      task = $stdin.tty? ? "" : $stdin.read.strip
      raise Failure, "no task on stdin" if task.empty?
      task
    end

    def workers_with_room(space)
      workers = @herdr.workers_in(space)
      raise Failure, "#{space["name"]} already has #{MAX_WORKERS} workers: #{workers.map { it[:name] }.join(', ')}" if workers.size >= MAX_WORKERS
      workers
    end

    def lead_name_or_new(own_pane)
      own_name = Shell.hc_json("get", @own_terminal, "--json").dig("labels", "name")
      return own_name if own_name
      @naming.free_name("lead").tap { @naming.name_lead(it, own_pane) }
    end

    def command_for(agent, folder, prompt, worker_name)
      settings = JSON.generate("hooks" => { "Stop" => [{ "hooks" => [{ "type" => "command", "command" => stop_command(worker_name), "timeout" => 10 }] }] })
      JSON.generate(["/bin/zsh", "-lic", "cd #{quote(folder)} && exec #{agent} --permission-mode auto --model #{quote(@options.model)} --settings #{quote(settings)} #{quote(prompt)}"])
    end

    def stop_command(worker_name) = "hc send #{@own_terminal} '#{worker_name} stopped'"

    def quote(text) = "'#{text.gsub("'", "'\\\\''")}'"
  end
end
