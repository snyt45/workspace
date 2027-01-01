require "fileutils"
require "json"
require "open3"
require_relative "../../../tools/lib/agent_launch"
require_relative "../../../tools/lib/failure"
require_relative "../../../tools/lib/hc"
require_relative "../../../tools/lib/herdr_app"
require_relative "../../../tools/lib/repo"
require_relative "../../../tools/lib/worktree_list"
require_relative "../start-worker/herdr"
require_relative "../start-worker/naming"

module Handoff
  class Switcher
    HANDOFF_DIR = "~/.cache/lead-handoff"
    WAIT_SECONDS = 300
    POLL_SECONDS = 0.2
    OLD_LEAD_TAB = "old lead"
    IDLE_SHELL = ["/bin/zsh -l"].freeze

    def initialize(text, own_terminal:, cxgo:)
      @text = text
      @own_terminal = own_terminal
      @cxgo = cxgo
      @herdr = StartWorker::Herdr.new(own_terminal)
      @naming = StartWorker::Naming.new(own_terminal, @herdr)
    end

    def call
      raise Failure, "no handoff text on stdin" if @text.strip.empty?
      space, own_pane = @herdr.find_own_space
      own = own_detail
      folder = main_checkout
      name = @naming.free_name("lead")
      agent = agent_for(own)
      path = write_handoff(name, own)
      terminal, = start_lead(space, name, folder, agent, path)
      wait_for_reply(name, terminal)
      hand_over(name, terminal)
      leave_old_tab(@herdr.own_tab(@herdr.find_own_space.first))
      @herdr.close_pane(own_pane)
    end

    private

    def own_detail = Hc.json("get", @own_terminal, "--json")

    def agent_for(own)
      return "cxgo" if @cxgo || ENV["CLAUDE_GO"] == "1" || own.dig("labels", "agent") == "cxgo"
      "claude"
    end

    def main_checkout
      repo = Repo.new(Dir.pwd)
      WorktreeList.parse(repo.git("worktree", "list", "--porcelain")).first&.path ||
        raise(Failure, "no main checkout for #{repo.dir}")
    rescue Repo::Failed => e
      raise Failure, "not inside a git repository: #{e.message}"
    end

    def write_handoff(name, own)
      dir = File.expand_path(HANDOFF_DIR)
      FileUtils.mkdir_p(dir)
      path = File.join(dir, "#{Time.now.strftime("%Y%m%d-%H%M")}-#{name}.txt")
      File.write(path, "#{preamble(name, own)}\n\n#{@text}")
      path
    end

    def preamble(name, own)
      own_name = own.dig("labels", "name")
      from = own_name ? "#{own_name}（#{@own_terminal}）" : @own_terminal
      <<~TEXT.rstrip
        前のリード #{from}からの引き継ぎです。あなたの名前は #{name} で、あなたの番号は $HC_TERMINAL_ID です。

        始める前に `hc label "$HC_TERMINAL_ID" handoff=#{@own_terminal}` を打って、前のリードに「引き継いだ」を伝えてください。頼まれている作業があればすぐ始め、無ければ待ってください。
      TEXT
    end

    def start_lead(space, name, folder, agent, path)
      argv = JSON.generate([agent, "--permission-mode", "auto", "--model", "opus", *AgentLaunch.disconnect_flags(folder)])
      terminal, pane = @herdr.open_tab(space, name: HerdrApp::LEAD_TAB, folder:, argv:, task: "/lead #{path} を読んで引き継いでください")
      @naming.name_worker(name, terminal, pane)
      @naming.label_worker(terminal, pane, agent: agent)
      [terminal, pane]
    end

    def wait_for_reply(name, terminal)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait_seconds
      until replied?(terminal)
        raise Failure, timeout_message(name, terminal) if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
        sleep POLL_SECONDS
      end
    end

    def replied?(terminal)
      Hc.json("get", terminal, "--json").dig("labels", "handoff") == @own_terminal
    rescue Hc::Failed
      false
    end

    def wait_seconds = @wait_seconds ||= Float(ENV.fetch("HANDOFF_WAIT_SECONDS", WAIT_SECONDS))

    def timeout_message(name, terminal)
      ["新しいリード #{name}（#{terminal}）から「引き継いだ」が届きませんでした（#{wait_seconds.round}秒待ちました）。ラベルも閉じることもしていません。",
       "新しいリードの画面の終わり:", Hc.screen_tail(terminal)].join("\n")
    end

    def hand_over(name, terminal)
      addresses = Hc.json("ls", "--json", "--label", "lead=#{@own_terminal}").fetch("terminals").map { it["address"] }
      addresses.each do |address|
        Hc.call("label", address, "lead=#{terminal}")
        Hc.call("send", address, "リードが替わりました。新しいリードは #{name}（#{terminal}）です。まだ返事をもらっていない報告があれば、新しいリードへもう一度送ってください")
      end
    end

    def leave_old_tab(tab)
      others = tab["terminals"].reject { it["terminal"] == @own_terminal }
      idle, staying = others.partition { idle_shell?(it["terminal"]) }
      idle.each { @herdr.close_pane(it["pane"]) }
      @herdr.rename_tab(OLD_LEAD_TAB, tab["id"]) if staying.any?
    end

    def idle_shell?(terminal)
      pid = Hc.json("get", terminal, "--json")["pid"]
      return false unless pid
      tty, = ps("tty=", "-p", pid.to_s)
      return false if tty.nil? || tty == "??"
      ps("args=", "-t", tty) == IDLE_SHELL
    rescue Hc::Failed, SystemCallError
      false
    end

    def ps(field, *args)
      out, status = Open3.capture2("ps", "-o", field, *args, err: File::NULL)
      status.success? ? out.lines(chomp: true).map(&:strip).reject(&:empty?) : []
    end
  end
end
