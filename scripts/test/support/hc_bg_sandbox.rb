require "json"
require "webrick"
require_relative "fake_commands"

class HcBgSandbox
  HC_BG = File.expand_path("../../../bin/bin/hc-bg", __dir__)
  NOBODY_ANSWERS = "http://127.0.0.1:9/".freeze

  attr_reader :project

  def initialize
    @fakes = FakeCommands.new
    @project = @fakes.git_repository("Feat-Foo_bar")
    @fakes.fake("hc")
    @server = nil
  end

  def remove
    @server&.shutdown
    @fakes.remove
  end

  def answering_url
    @server = WEBrick::HTTPServer.new(Port: 0, Logger: WEBrick::Log.new(File::NULL), AccessLog: [])
    @server.mount_proc("/") { |_request, response| response.body = "ok" }
    Thread.new { @server.start }
    "http://127.0.0.1:#{@server.config[:Port]}/"
  end

  def hc_bg(*args, cwd: @project, env: {})
    @fakes.run(HC_BG, *args, cwd: cwd, env: env)
  end

  def folder(*parts)
    @fakes.folder(*parts)
  end

  def hc_calls
    @fakes.calls("hc")
  end

  def hc_fails
    @fakes.fake("hc", status: 1)
  end

  def hc_prints_on_read(output)
    @fakes.fake("hc", replies_by_leading_words: { "read" => output })
  end

  def run_call(name, cwd, *command, label: "hc-bg=#{@project}")
    ["run", "--bg", "--json", "--no-parent", "--name", name, "--cwd", cwd, "--label", label, "--", *command]
  end

  def terminal(address, name:, state: "live", created_ms: 1, argv: ["yarn"], labels: { "hc-bg" => @project })
    { "address" => address, "name" => name, "state" => state, "created_ms" => created_ms,
      "argv" => argv, "cwd" => @project, "labels" => labels }
  end

  def hc_knows(*terminals)
    replies = { "ls" => { "terminals" => terminals }.to_json }
    terminals.each { |t| replies["get #{t['address']}"] = t.to_json }
    @fakes.fake("hc", replies_by_leading_words: replies)
  end

  def hc_lists(live:, all:)
    @fakes.fake("hc", replies_by_leading_words: {
      "ls --json" => listing(live),
      "ls --all --json" => listing(all)
    })
  end

  private

  def listing(addresses)
    { "terminals" => addresses.map { |address| { "address" => address } } }.to_json
  end
end
