require "timeout"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "browser"
require_relative "../lib/fake_terminal_browser"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  let(:run_folder) { Dir.mktmpdir("talk-run-", "/tmp") }
  let(:talk_bin) { File.join(Sandbox::DOTFILES, "harness/tools/talk/talk") }
  let(:app) { sandbox.path("dist", Talk::Browser::VERSION) }
  let(:fake) { sandbox.folder("fake") }
  let(:report) { write_report("first") }
  let(:env) { { "TERMINAL_BROWSER_DIR" => sandbox.path("dist"), "TALK_RUN_DIR" => run_folder } }

  before { FakeTerminalBrowser.install(sandbox, fake) }

  after do
    (@started || []).each { stop_process(it) }
    recorded("daemon.pid", "page.pid", "helper.pid").each { stop_process(it.to_i) }
    FileUtils.rm_rf(run_folder)
    sandbox.cleanup
  end

  def stop_process(pid)
    Process.kill("KILL", pid)
  rescue Errno::ESRCH, Errno::EPERM
    nil
  end

  def alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end

  def recorded(*names) = names.filter_map { File.read(File.join(fake, it)) if File.exist?(File.join(fake, it)) }
  def record(name) = recorded(name).first

  def write_report(name)
    File.write(File.join(fake, "#{name}.html"), "<p>#{name}</p>")
    file = File.join(fake, "#{name}.json")
    File.write(file, JSON.generate("title" => "題 #{name}", "body" => "本文 #{name}", "page" => "#{name}.html"))
    file
  end

  def start_show
    input, screen = IO.pipe
    pid = spawn({ **ENV.to_h.slice("HOME"), **self.env }, talk_bin, "show", report, in: input, out: screen, err: screen)
    [input, screen].each(&:close)
    (@started ||= []) << pid
    pid
  end

  def turn(path) = sandbox.run([talk_bin, "turn", path], env: env.merge("HC_TERMINAL_ID" => "T1", "TERM_PROGRAM" => "ghostty"))

  def wait_for(seconds = 8) = Timeout.timeout(seconds) { sleep 0.02 until yield }
  def wait_for_page(seconds = 8) = wait_for(seconds) { record("page.pid") }
  def finish(pid) = Timeout.timeout(10) { Process.wait2(pid).last }
  def close_page = File.write(File.join(fake, "close"), "")
  def page_url(name) = "file://#{File.join(fake, "#{name}.html")}"
  def pids = %w[daemon.pid page.pid helper.pid].filter_map { record(it)&.to_i }

  requirement "talk は、show で報告のページを terminal-browser に出し、ページが閉じるまで終わらない" do
    it "常駐を起こしてページを開き、閉じたら終了コード0で終わり、起こした物を残さない" do
      show = start_show
      wait_for_page
      expect(record("url")).to eq page_url("first")
      expect(record("daemon.argv")).to eq "#{app}/browser/dist/main.js --daemon --use-mock-keychain"
      expect(Process.wait(show, Process::WNOHANG)).to be nil
      close_page
      expect(finish(show).exitstatus).to eq 0
      expect(pids.select { alive?(it) }).to eq []
    end
  end

  requirement "talk は、turn で、開いているページを渡された報告のページに同じタブのまま替える" do
    it "タブのある browser に goto を打ち、続けて action done を打つ" do
      show = start_show
      wait_for_page
      result = turn(write_report("second page"))
      expect([result.stderr, result.exit_code]).to eq ["", 0]
      calls = File.readlines(File.join(fake, "calls")).map { JSON.parse(it) }
      actions = calls.select { it["argv"].first == "action" }
      expect(actions.map { it["argv"] }).to eq [
        ["action", "--browser", "2-1", "--", "goto", "file://#{File.join(fake, 'second%20page.html')}"],
        ["action", "done", "--browser", "2-1"],
      ]
      expect(actions.first["env"]).to include("TERM" => "xterm-256color")
      expect(actions.first["env"].keys).not_to include("TERM_PROGRAM", "HC_TERMINAL_ID")
      close_page
      expect(finish(show).exitstatus).to eq 0
    end
  end
end
