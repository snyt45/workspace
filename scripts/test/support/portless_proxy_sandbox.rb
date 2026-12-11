require_relative "sandbox"

class PortlessProxySandbox < Sandbox
  INSTALL = File.expand_path("../../portless-proxy/install.sh", __dir__)
  PLIST_IN_DOTFILES = File.expand_path("../../portless-proxy/sh.portless.proxy.plist", __dir__)

  def initialize
    super
    registered = path("registered")
    fake_command("launchctl", then_ruby: <<~RUBY)
      case ARGV.first
      when "print" then exit(File.exist?("#{registered}") ? 0 : 1)
      when "bootout" then File.delete("#{registered}")
      when "bootstrap" then exit 1 if File.exist?("#{path('bootstrap-fails')}")
                            File.write("#{registered}", "")
      end
    RUBY
  end

  def proxy_is_registered
    write("registered", "")
  end

  def install(bootstrap_fails: false)
    write("bootstrap-fails", "") if bootstrap_fails
    run([INSTALL], env: { "HOME" => path("home") })
  end

  def launchctl_calls
    calls("launchctl").map(&:first)
  end

  def installed_plist
    read("home/Library/LaunchAgents/sh.portless.proxy.plist")
  end
end
