require "json"
require_relative "sandbox"

class PortlessSwitchSandbox < Sandbox
  PORTLESS_SWITCH = File.expand_path("../../../bin/bin/portless-switch", __dir__)

  def initialize
    super
    fzf_is_closed
    running
  end

  def switch(*args)
    run([PORTLESS_SWITCH, *args])
  end

  def running(*routes)
    fake_command("portless", replies: { "list" => { "routes" => routes }.to_json })
  end

  def portless_fails
    fake_command("portless", exit_code: 1)
  end

  def route(hostname)
    { "hostname" => hostname, "port" => 4000, "url" => "http://#{hostname}" }
  end

  def api_pointing_at(hostname)
    { "hostname" => "api.localhost", "port" => 80, "url" => "http://api.localhost",
      "upstream" => { "tls" => false, "host" => hostname } }
  end

  def fzf_picks(worktree_name)
    fake_command("fzf", reads_input: true, picks: " #{worktree_name} ")
  end

  def fzf_is_closed
    fake_command("fzf", reads_input: true)
  end

  def menu_shown_for(name)
    switch(name)
    input("fzf").lines.map(&:chomp)
  end

  def header_shown_for(name)
    switch(name)
    fzf_option("--header=").lines.map(&:chomp)
  end

  def prompt_shown_for(name)
    switch(name)
    fzf_option("--prompt=")
  end

  def aliases
    calls("portless").select { |args| args.first == "alias" }
  end

  private

  def fzf_option(prefix)
    calls("fzf").first.find { |option| option.start_with?(prefix) }.sub(prefix, "")
  end
end
