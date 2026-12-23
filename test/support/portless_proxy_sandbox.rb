require_relative "../../harness/test/sandbox"

class PortlessProxySandbox < Sandbox
  INSTALL = File.join(DOTFILES, "scripts/portless-proxy/install.sh")
  PLIST_IN_DOTFILES = File.join(DOTFILES, "scripts/portless-proxy/sh.portless.proxy.plist")
  LAUNCHCTL = <<~'RUBY'
    case ARGV.first
    when "print" then exit(switched_on?("launchctl has the proxy") ? 0 : 1)
    when "bootout" then switch_off("launchctl has the proxy")
    when "bootstrap"
      exit 1 if switched_on?("bootstrap fails")
      switch_on("launchctl has the proxy")
    end
  RUBY

  def initialize
    super
    fake_command("launchctl", then_ruby: LAUNCHCTL)
  end

  def proxy_is_registered = switch_on("launchctl has the proxy")

  def install(bootstrap_fails: false)
    switch_on("bootstrap fails") if bootstrap_fails
    run([INSTALL], env: { "HOME" => path("home") })
  end

  def launchctl_calls = calls("launchctl").map(&:first)
  def installed_plist = read("home/Library/LaunchAgents/sh.portless.proxy.plist")
end
