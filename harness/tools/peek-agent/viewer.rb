require "open3"
require "tempfile"
require_relative "failed"

module PeekAgent
  class Viewer
    HISTORY_LINES = 3000

    def initialize(terminal, own_address: ENV["HC_TERMINAL_ID"])
      @terminal = terminal
      @own_address = own_address.to_s
    end

    def attach = watch("--history", HISTORY_LINES.to_s)

    def observe = watch("--observe")

    # 理由: 読み終えるまで nvim が file を開いているので、exec せず、終わってから消す
    def read
      text, status = Open3.capture2("hc", "read", "--lines", HISTORY_LINES.to_s, @terminal.address)
      raise Failed, "hc read failed" unless status.success?
      Tempfile.create(["peek-agent", ".txt"]) do |file|
        file.write(text)
        file.flush
        system("nvim", "-R", "+normal! G", file.path)
      end
      0
    end

    private

    # attach している間、このペインの端末に peek.origin=<映している番号> を付ける（herdr-mods の agent-cards が読む）
    # 理由: 抜けた後に札を消すので、exec でなく system で待つ。ensure はペインを閉じたとき（SIGHUP）も通る
    def watch(*options)
      label_own_terminal("peek.origin=#{@terminal.address}")
      begin
        attached = system("hc", "attach", *options, @terminal.address)
      ensure
        label_own_terminal("peek.origin=")
      end
      attached ? 0 : 1
    end

    def label_own_terminal(label)
      system("hc", "label", @own_address, label, out: File::NULL) unless @own_address.empty?
    end
  end
end
