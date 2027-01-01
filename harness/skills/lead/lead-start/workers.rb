require_relative "../../../tools/lib/failure"
require_relative "../../../tools/lib/herdr_app"
require_relative "../start-worker/herdr"
module LeadStart
  class Herdr < StartWorker::Herdr
    # 理由: サイドバーは、一番左のタブの最初の端末の場所で、space の名前と親子を決める。作業者のタブが左に来ると、worktree の space が入れ子にならない
    def move_own_tab(space)
      tab = space["tabs"].find { it["terminals"].any? { |terminal| terminal["terminal"] == @own_terminal } }
      run("tab.rename", "--id", tab["id"], "--name", HerdrApp::LEAD_TAB)
      run("tab.move", "--id", tab["id"], "--index", "1")
    end
  end

  class Workers
    def initialize(own_terminal:)
      @own_terminal, @herdr = own_terminal, Herdr.new(own_terminal)
    end

    def call
      return [["herdr の外"], true] if @own_terminal.empty?
      space, = @herdr.find_own_space
      problem = tab_problem(space)
      [[problem, *@herdr.workers_in(space).map { row(it) }].compact, problem.nil?]
    end

    private

    def tab_problem(space)
      @herdr.move_own_tab(space)
      nil
    rescue Failure, SystemCallError => e
      e.message
    end

    def row(worker)
      "name: #{worker[:name]}  terminal: #{worker[:terminal]}  status: #{worker[:status] || '-'}  task: #{worker[:task] || '-'}  worktree: #{worker[:worktree] || '-'}"
    end
  end
end
