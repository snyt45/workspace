require_relative "../lib/terminal_browser"

module AgentFiles
  class PageView
    KEYS = File.join(File.dirname(File.realpath(__FILE__)), "page_keys.mjs")

    def initialize(env: ENV)
      @env = env
      @browser = TerminalBrowser.new(env:, home: File.join(Dir.home, ".cache/agent-files/terminal-browser"),
                                     run: env.fetch("AGENT_FILES_RUN_DIR") { "/tmp/agent-files-#{Process.uid}" })
    end

    def in_herdr? = !@env["HC_TERMINAL_ID"].to_s.empty?

    def available? = in_herdr? && @browser.installed?

    def show(file)
      @browser.show(TerminalBrowser.file_url(file), companion: ->(devtools) { ["node", KEYS, devtools] })
    end
  end
end
