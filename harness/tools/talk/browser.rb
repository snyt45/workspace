require_relative "../lib/terminal_browser"
require_relative "failed"
require_relative "markdown"

module Talk
  class Browser < TerminalBrowser
    BRIDGE = File.join(__dir__, "page_bridge.mjs")

    def initialize(env: ENV)
      super(env:, failed: Failed, home: File.join(Dir.home, ".cache/talk/terminal-browser"),
            run: env.fetch("TALK_RUN_DIR") { "/tmp/talk-#{Process.uid}" })
    end

    def show(url, report_folder:)
      super(url, companion: ->(devtools) { ["node", BRIDGE, devtools, report_folder, Markdown::MODULES] })
    end

    def turn(url)
      key = daemon_answers? && open_browser_key
      raise Failed, "開いているページがありません" unless key
      begin
        run_command("action", "--browser", key, "--", "goto", url)
      ensure
        run_command("action", "done", "--browser", key)
      end
    end

    private

    def start_companion(companion)
      super
    rescue Failed, SystemCallError
      nil
    end

    def raise_companion_failure = nil

    def busy_reason = "前の talk show が終わりません"
    def running_reason = "#{super}（pkill -f 'browser/dist/main.js [-]-daemon' で止まります。agent-files が開いているページも閉じます）"

    # 理由: action が起こす agent-browser は親を離れて動き、常駐を止めても残る
    def stop_helpers
      pattern = "^#{File.join(@app, "agent-browser/").gsub(/[.\[\]()*+?{}|^$\\]/) { "\\#{it}" }}"
      return unless system("pkill", "-TERM", "-f", pattern)
      return if wait_until(STOP_SECONDS) { !system("pgrep", "-f", pattern, out: File::NULL) }
      system("pkill", "-KILL", "-f", pattern)
    end

    # 理由: 素の ls は同じ端末の物しか出さない。閉じた後の物は、タブが空のまま残ることがある
    def open_browser_key
      browsers = JSON.parse(run_command("ls", "--all", "--json")).fetch("browsers")
      browsers.find { !it.fetch("tabs").empty? && File.socket?(it.fetch("socket")) }&.fetch("key")
    end
  end
end
