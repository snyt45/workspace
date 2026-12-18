require "json"
require_relative "sandbox"

class PortlessSwitchSandbox < Sandbox
  PORTLESS_SWITCH = File.join(DOTFILES, "harness/tools/portless-switch/portless-switch")

  def initialize
    super
    fzf_is_closed
    running
  end

  def switch(*args) = run([PORTLESS_SWITCH, *args])
  def running(*routes) = fake_command("portless", replies: { "list" => { "routes" => routes }.to_json })
  def portless_fails = fake_command("portless", exit_code: 1)
  def route(hostname) = { "hostname" => hostname, "port" => 4000, "pid" => 100, "url" => "http://#{hostname}" }
  def alias_to_port(hostname, port) = route(hostname).merge("port" => port, "pid" => 0)

  def api_pointing_at(hostname)
    { "hostname" => "api.localhost", "port" => 80, "pid" => 0, "url" => "http://api.localhost",
      "upstream" => { "tls" => false, "host" => hostname } }
  end

  def fzf_picks(worktree_name) = fake_command("fzf", reads_input: true, picks: " #{worktree_name} ")
  def fzf_is_closed = fake_command("fzf", reads_input: true)

  def menu_shown_for(name)
    switch(name)
    input("fzf").lines(chomp: true)
  end

  def header_shown_for(name)
    switch(name)
    fzf_option("--header=").lines(chomp: true)
  end

  def prompt_shown_for(name)
    switch(name)
    fzf_option("--prompt=")
  end

  def aliases = calls("portless").select { it.first == "alias" }

  private

  def fzf_option(prefix) = calls("fzf").first.find { it.start_with?(prefix) }.delete_prefix(prefix)
end
