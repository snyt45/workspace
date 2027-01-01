require "rbconfig"
require_relative "../lib/terminal_browser"

module FakeTerminalBrowser
  module_function

  def fake_script(sandbox, fake, path, body)
    file = sandbox.write("dist/#{TerminalBrowser::VERSION}/#{path}", <<~RUBY, executable: true)
      #!#{RbConfig.ruby}
      require "socket"
      FAKE = ENV.fetch("FAKE_TERMINAL_BROWSER") { #{fake.dump} }
      def record(name, text) = File.write(File.join(FAKE, name), text)
      def recorded?(name) = File.exist?(File.join(FAKE, name))
      def record_setup(name)
        file = File.join(ENV.fetch("XDG_STATE_HOME"), "terminal-browser/setup-version")
        record(name, File.exist?(file) ? File.read(file) : "")
      end
      #{body}
    RUBY
    file
  end

  def install(sandbox, fake)
    fake_script(sandbox, fake, "electron/terminal-browser.app/Contents/MacOS/terminal-browser", <<~'RUBY')
      exit 1 if recorded?("daemon_fails")
      folder = File.join(ENV.fetch("XDG_RUNTIME_DIR"), "terminal-browser-fake")
      Dir.mkdir(folder) unless File.directory?(folder)
      path = File.join(folder, "daemon.sock")
      File.delete(path) if File.exist?(path)
      server = UNIXServer.new(path)
      warn "DevTools listening on ws://127.0.0.1:1/devtools/browser/fake" unless recorded?("no_devtools")
      record("daemon.pid", Process.pid.to_s)
      record("daemon.argv", ARGV.join(" "))
      record_setup("daemon.setup")
      at_exit { File.delete(path) }
      trap("TERM") do
        record("stopping", "")
        sleep 1 if recorded?("slow_stop")
        exit
      end
      loop { server.accept.close }
    RUBY
    fake_script(sandbox, fake, "bin/terminal-browser", <<~'RUBY')
      exit unless ARGV.first == "open"
      record("url", ARGV[1])
      record_setup("page.setup")
      record("page.pid", Process.pid.to_s)
      sleep 0.02 until recorded?("close")
    RUBY
  end
end
