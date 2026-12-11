require_relative "sandbox"

class LaunchctlWorld
  INSTALL = File.expand_path("../../portless-proxy/install.rb", __dir__)
  PLIST_IN_DOTFILES = File.expand_path("../../portless-proxy/sh.portless.proxy.plist", __dir__)

  def initialize
    @sandbox = Sandbox.new
    @sandbox.fake_command("bin/launchctl", <<~SH)
      echo "$1" >> "#{calls_file}"
      case "$1" in
        print) [ -e "#{registered_flag}" ] ;;
        bootout) rm "#{registered_flag}" ;;
        bootstrap) [ -z "$BOOTSTRAP_FAILS" ] && touch "#{registered_flag}" ;;
      esac
    SH
  end

  def cleanup
    @sandbox.cleanup
  end

  def proxy_is_registered
    FileUtils.touch(registered_flag)
  end

  def run(*args, bootstrap_fails: false)
    env = {
      "HOME" => @sandbox.path("home"),
      "PATH" => "#{@sandbox.path('bin')}:#{ENV['PATH']}",
      "BOOTSTRAP_FAILS" => bootstrap_fails ? "1" : nil,
    }
    @sandbox.run([INSTALL, *args], env: env)
  end

  def launchctl_calls
    File.exist?(calls_file) ? File.read(calls_file).split : []
  end

  def installed_plist
    @sandbox.read("home/Library/LaunchAgents/sh.portless.proxy.plist")
  end

  private

  def calls_file
    @sandbox.path("calls")
  end

  def registered_flag
    @sandbox.path("registered")
  end
end
