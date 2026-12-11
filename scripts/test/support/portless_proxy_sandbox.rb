require_relative "sandbox"

class PortlessProxySandbox < Sandbox
  INSTALL = File.expand_path("../../portless-proxy/install.sh", __dir__)
  PLIST_IN_DOTFILES = File.expand_path("../../portless-proxy/sh.portless.proxy.plist", __dir__)

  def initialize
    super
fake_command("launchctl", then_ruby: <<~'RUBY')
  case ARGV.first
  when "print" then exit(switched_on?("launchctl has the proxy") ? 0 : 1)
  when "bootout" then switch_off("launchctl has the proxy")
  when "bootstrap" then exit 1 if switched_on?("bootstrap fails")
                        switch_on("launchctl has the proxy")
  end
RUBY
  end

  def proxy_is_registered
    switch_on("launchctl has the proxy")
  end

  def install(bootstrap_fails: false)
    switch_on("bootstrap fails") if bootstrap_fails
    run([INSTALL], env: { "HOME" => path("home") })
  end

  def launchctl_calls
    calls("launchctl").map(&:first)
  end

  def installed_plist
    read("home/Library/LaunchAgents/sh.portless.proxy.plist")
  end
end
