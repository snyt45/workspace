require "json"
require "open3"
require_relative "../../../tools/gate/work"
require_relative "../../../tools/gate/workers"
require_relative "../../../tools/lib/hc"
require_relative "agent_choice"
require_relative "failure"
require_relative "herdr"
require_relative "naming"
require_relative "rules"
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
      choice = AgentChoice.new(claude: @options.claude).call
      prompt = "#{@rules.text(lead:)}\n#{task}"
      worktree = top_folder(folder)
      terminal, pane = @herdr.start(space, workers, command_for(choice.agent, folder, prompt, worker_name))
      @naming.name_worker(worker_name, terminal, pane)
      @naming.label_worker(terminal, pane, lead: @own_terminal, agent: choice.agent, worktree: File.basename(worktree), task: @options.task)
      label_gate(terminal, worktree)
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

    def top_folder(folder) = Repo.at(folder)&.dir || folder

    def label_gate(terminal, folder)
      return unless Gate::Work.new(folder).open?
      Gate::Label.write(terminal, Gate::Workers::WORKING)
    rescue Repo::Failed, SystemCallError
      nil
    end

    def workers_with_room(space)
      workers = @herdr.workers_in(space)
      raise Failure, "#{space["name"]} already has #{MAX_WORKERS} workers: #{workers.map { it[:name] }.join(', ')}" if workers.size >= MAX_WORKERS
      workers
    end

    def lead_name_or_new(own_pane)
      own_name = Hc.json("get", @own_terminal, "--json").dig("labels", "name")
      return own_name if own_name
      @naming.free_name("lead").tap { @naming.name_lead(it, own_pane) }
    end

    def command_for(agent, folder, prompt, worker_name)
      settings = JSON.generate("hooks" => { "Stop" => [{ "hooks" => [{ "type" => "command", "command" => stop_command(worker_name), "timeout" => 10 }] }] })
      JSON.generate(["/bin/zsh", "-lic", "cd #{quote(folder)} && exec #{agent} --permission-mode auto --model #{quote(@options.model)} #{disconnect_flags(folder)}--settings #{quote(settings)} #{quote(prompt)}"])
    end

    def disconnect_flags(folder) = dotfiles?(folder) ? "--strict-mcp-config --no-chrome " : ""

    def dotfiles?(folder)
      common_dir, = Open3.capture2("git", "-C", folder, "rev-parse", "--path-format=absolute", "--git-common-dir", err: File::NULL)
      File.identical?(common_dir.chomp, File.join(Dir.home, ".dotfiles/.git"))
    end

    # 理由: リードは引き継ぎで替わるので、送り先は命令に書き込まず、止まった時に作業者の端末の lead の札から引く。札が付く前に失敗して残った作業者は、立てたリードに送る
    def stop_command(worker_name) = %(hc send "$(hc get "$HC_TERMINAL_ID" --json | jq -r '.labels.lead // "#{@own_terminal}"')" '#{worker_name} stopped')

    def quote(text) = "'#{text.gsub("'", "'\\\\''")}'"
  end
end
