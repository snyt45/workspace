require "fileutils"
require "json"
require "open3"
require "socket"
require_relative "failed"

module Talk
  class Browser
    VERSION = "0.19.0"
    LOCK_SECONDS = 2
    START_SECONDS = 5
    STOP_SECONDS = 3
    SIGNALS = %w[TERM HUP INT]

    def initialize(env: ENV)
      versions = env.fetch("TERMINAL_BROWSER_DIR") { File.join(Dir.home, ".local/share/terminal-browser-dist") }
      @app = File.join(versions, VERSION)
      @home = File.join(Dir.home, ".cache/talk/terminal-browser")
      # 理由: 長いパスだと terminal-browser の action がソケットにつながらない（33文字以内）
      @run = env.fetch("TALK_RUN_DIR") { "/tmp/talk-#{Process.uid}" }
    end

    def show(url)
      require_installed
      prepare_folders
      holding_the_lock do
        refuse_running_daemon
        with_daemon { open_page(url) }
      end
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

    def require_installed
      return if File.executable?(command) && File.executable?(electron)
      raise Failed, "terminal-browser がありません。mise run terminal-browser で入れてください"
    end

    def prepare_folders
      FileUtils.mkdir_p(@run, mode: 0o700)
      stat = File.lstat(@run)
      raise Failed, "#{@run} が自分のフォルダではありません" unless stat.directory? && stat.uid == Process.uid
      File.chmod(0o700, @run)
      folders.each_value { FileUtils.mkdir_p(it) }
      # 理由: この記録が無いと、terminal-browser は初回の設定をして ~/.claude などの skills にリンクを作る
      FileUtils.mkdir_p(File.join(folders["XDG_STATE_HOME"], "terminal-browser"))
      File.write(File.join(folders["XDG_STATE_HOME"], "terminal-browser/setup-version"), "v#{VERSION} #{@app}\n")
    end

    def holding_the_lock
      File.open(File.join(@run, "show.lock"), File::RDWR | File::CREAT, 0o600) do |lock|
        wait_until(LOCK_SECONDS) { lock.flock(File::LOCK_EX | File::LOCK_NB) } or
          raise Failed, "前の talk show が終わりません"
        yield
      end
    end

    def refuse_running_daemon
      return unless daemon_answers?
      raise Failed, "terminal-browser がもう動いています（pkill -f 'browser/dist/main.js [-]-daemon' で止まります）"
    end

    def with_daemon
      run_command("config", "set", "updates.check", "off")
      daemon = spawn(environment, electron, File.join(@app, "browser/dist/main.js"), "--daemon", "--use-mock-keychain",
                     in: File::NULL, %i[out err] => log("daemon"))
      wait_for_daemon(daemon)
      yield
    ensure
      if daemon
        uninterrupted do
          stop(daemon)
          stop_action_helpers
        end
      end
    end

    def wait_for_daemon(daemon)
      wait_until(START_SECONDS) { daemon_answers? || exited?(daemon) }
      raise Failed, "terminal-browser が起きません（ログ: #{log('daemon')}）" unless daemon_answers?
    end

    def open_page(url)
      page = spawn(environment, command, "open", url, err: log("open"))
      status = Process.wait2(page).last
      page = nil
      return if status.success?
      raise Failed, "terminal-browser が開けません: #{File.read(log('open')).lines.last.to_s.strip}"
    ensure
      uninterrupted { stop(page) } if page
    end

    def stop(pid)
      return if exited?(pid)
      Process.kill("TERM", pid)
      return if wait_until(STOP_SECONDS) { exited?(pid) }
      Process.kill("KILL", pid)
      Process.wait(pid)
    end

    # 理由: action が起こす agent-browser は親を離れて動き、常駐を止めても残る
    def stop_action_helpers
      pattern = "^#{File.join(@app, "agent-browser/").gsub(/[.\[\]()*+?{}|^$\\]/) { "\\#{it}" }}"
      return unless system("pkill", "-TERM", "-f", pattern)
      return if wait_until(STOP_SECONDS) { !system("pgrep", "-f", pattern, out: File::NULL) }
      system("pkill", "-KILL", "-f", pattern)
    end

    # 理由: 後片付けの途中でシグナルが例外になると、起こした物が残る。届いた分は片付けの後に上げる
    def uninterrupted
      received = nil
      previous = SIGNALS.to_h { |signal| [signal, Signal.trap(signal) { received ||= signal }] }
      yield
    ensure
      previous&.each { |signal, handler| Signal.trap(signal, handler) }
      raise SignalException, received if received
    end

    def exited?(pid)
      !Process.wait(pid, Process::WNOHANG).nil?
    rescue Errno::ECHILD
      true
    end

    def wait_until(seconds)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      loop do
        return true if yield
        return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        sleep 0.02
      end
    end

    def daemon_answers?
      Dir.glob(File.join(@run, "terminal-browser-*/daemon.sock")).any? do |socket|
        UNIXSocket.new(socket).close
        true
      rescue SystemCallError
        false
      end
    end

    # 理由: 素の ls は同じ端末の物しか出さない。閉じた後の物は、タブが空のまま残ることがある
    def open_browser_key
      browsers = JSON.parse(run_command("ls", "--all", "--json")).fetch("browsers")
      browsers.find { !it.fetch("tabs").empty? && File.socket?(it.fetch("socket")) }&.fetch("key")
    end

    # 理由: TERM_PROGRAM と HC_TERMINAL_ID を残すと、action は Ghostty の窓を探して失敗する
    def run_command(*args)
      env = environment.merge("TERM_PROGRAM" => nil, "HC_TERMINAL_ID" => nil, "TERM" => "xterm-256color")
      out, err, status = Open3.capture3(env, command, *args)
      return out if status.success?
      raise Failed, "terminal-browser #{args.first} が失敗しました: #{(err + out).lines.last.to_s.strip}"
    end

    def environment
      { "TERMINAL_BROWSER_DIST_ROOT" => @app, "DO_NOT_TRACK" => "1", "NATIVE_SCROLL_HELPER" => "/usr/bin/false",
        "TERMINAL_BROWSER_NO_CHROME" => "1", **folders }
    end

    def folders
      { "XDG_DATA_HOME" => File.join(@home, "data"), "XDG_STATE_HOME" => File.join(@home, "state"),
        "XDG_CACHE_HOME" => File.join(@home, "cache"), "XDG_CONFIG_HOME" => File.join(@home, "config"),
        "XDG_RUNTIME_DIR" => @run }
    end

    def command = File.join(@app, "bin/terminal-browser")
    def electron = File.join(@app, "electron/terminal-browser.app/Contents/MacOS/terminal-browser")
    def log(name) = File.join(@home, "#{name}.log")
  end
end
