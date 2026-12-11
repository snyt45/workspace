require "json"
require_relative "fake_commands"

class PortlessSwitchSandbox
  PORTLESS_SWITCH = File.expand_path("../../../bin/bin/portless-switch", __dir__)

  def initialize
    @fakes = FakeCommands.new
    fzf_is_closed
    running
  end

  def remove
    @fakes.remove
  end

  def switch(*args)
    @fakes.run(PORTLESS_SWITCH, *args, cwd: @fakes.root)
  end

  def running(*routes)
    @fakes.fake("portless", replies_by_leading_words: { "list" => { "routes" => routes }.to_json })
  end

  def portless_fails
    @fakes.fake("portless", status: 1)
  end

  def route(hostname)
    { "hostname" => hostname, "port" => 4000, "url" => "http://#{hostname}" }
  end

  def api_pointing_at(hostname)
    { "hostname" => "api.localhost", "port" => 80, "url" => "http://api.localhost",
      "upstream" => { "tls" => false, "host" => hostname } }
  end

  def fzf_picks(worktree_name)
    @fakes.fake_chooser("fzf", choose: worktree_name)
  end

  def fzf_is_closed
    @fakes.fake_closed_chooser("fzf")
  end

  def menu_shown_for(name)
    switch(name)
    @fakes.input("fzf").lines.map(&:chomp)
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
    @fakes.calls("portless").select { |args| args.first == "alias" }
  end

  private

  def fzf_option(prefix)
    @fakes.calls("fzf").first.find { |option| option.start_with?(prefix) }.sub(prefix, "")
  end
end
