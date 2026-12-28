module PeekAgent
  class Viewer
    HISTORY_LINES = 3000

    def initialize(terminal, own_address: ENV["HC_TERMINAL_ID"])
      @terminal = terminal
      @own_address = own_address.to_s
    end

    # attach している間、このペインの端末に peek.origin=<映している番号> を付ける（herdr-mods の agent-cards が読む）
    # 理由: 抜けた後に札を消すので、exec でなく system で待つ。ensure はペインを閉じたとき（SIGHUP）も通る
    def attach
      label_own_terminal("peek.origin=#{@terminal.address}")
      begin
        attached = system("hc", "attach", "--history", HISTORY_LINES.to_s, @terminal.address)
      ensure
        label_own_terminal("peek.origin=")
      end
      attached ? 0 : 1
    end

    private

    def label_own_terminal(label)
      system("hc", "label", @own_address, label, out: File::NULL) unless @own_address.empty?
    end
  end
end
