require "json"
require "socket"
require_relative "sandbox"

class HcBgSandbox < Sandbox
  HC_BG = File.join(DOTFILES, "bin/bin/hc-bg")
  NOBODY_ANSWERS = "http://127.0.0.1:9/".freeze

  attr_reader :project

  def initialize
    super
    @project = git_repository("Feat-Foo_bar")
    fake_command("hc")
  end

  def cleanup
    @server&.close
    super
  end

  def answering_url
    @server = TCPServer.new("127.0.0.1", 0)
    Thread.new do
      loop { answer_ok(@server.accept) }
    rescue IOError
      nil
    end
    "http://127.0.0.1:#{@server.addr[1]}/"
  end

  def hc_bg(*args, cwd: @project, env: {})
    run([HC_BG, *args], env: env, chdir: cwd)
  end

  def hc_calls
    calls("hc")
  end

  def hc_fails
    fake_command("hc", exit_code: 1)
  end

  def hc_prints_on_read(output)
    fake_command("hc", replies: { "read" => output })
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
    fake_command("hc", replies: replies)
  end

  def hc_lists(live:, all:)
    fake_command("hc", replies: { "ls --json" => listing(live), "ls --all --json" => listing(all) })
  end

  private

  def listing(addresses)
    { "terminals" => addresses.map { |address| { "address" => address } } }.to_json
  end

  def answer_ok(client)
    client.gets
    client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
    client.close
  end
end
