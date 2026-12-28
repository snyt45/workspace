require "json"
require "open3"
require_relative "failed"
require_relative "../lib/hc"

module Talk
  # 理由: cwd も space の folder も実際のリポジトリとずれることがあるので、端末のラベルの space の id から名前を引く
  class Space
    def initialize(terminal: ENV["HC_TERMINAL_ID"].to_s)
      @terminal = terminal
    end

    def name
      raise Failed, "herdr の外では書けません（HC_TERMINAL_ID がありません）" if @terminal.empty?
      id = space_id
      space = spaces.find { it["id"] == id }
      raise Failed, "herdr-app ls に space #{id} がありません" unless space
      space.fetch("name")
    end

    private

    def space_id
      id = Hc.json("get", @terminal).dig("labels", "herdr.space")
      raise Failed, "端末 #{@terminal} は herdr の space にありません（ラベル herdr.space がありません）" unless id
      id
    rescue Hc::Failed, Errno::ENOENT => e
      raise Failed, "端末 #{@terminal} を調べられません（hc get が失敗しました: #{e.message}）"
    end

    def spaces
      output, status = Open3.capture2("herdr-app", "ls")
      raise Failed, "herdr-app ls が失敗しました" unless status.success?
      JSON.parse(output).fetch("spaces")
    rescue Errno::ENOENT => e
      raise Failed, "herdr-app ls が失敗しました: #{e.message}"
    end
  end
end
