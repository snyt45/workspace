require "open3"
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

  def write_report(name, page: true)
    File.write(File.join(fake, "#{name}.html"), "<p>#{name}</p>") if page
    file = File.join(fake, "#{name}.json")
    File.write(file, JSON.generate("title" => "題 #{name}", "body" => "本文 #{name}", "page" => ("#{name}.html" if page)))
    file
  end

  def start_show(path = report, *options, env: {})
    input, keys = IO.pipe
    output, screen = IO.pipe
    pid = spawn({ **ENV.to_h.slice("HOME"), **self.env, **env }, talk_bin, "show", path, *options, in: input, out: screen, err: screen)
    [input, screen].each(&:close)
    (@started ||= []) << pid
    { pid:, keys:, output: }
  end

  def turn(path) = sandbox.run([talk_bin, "turn", path], env: env.merge("HC_TERMINAL_ID" => "T1", "TERM_PROGRAM" => "ghostty"))

  def wait_for(seconds = 8) = Timeout.timeout(seconds) { sleep 0.02 until yield }
  def wait_for_page(seconds = 8) = wait_for(seconds) { record("page.pid") }
  def finish(show) = Timeout.timeout(10) { Process.wait2(show[:pid]).last }
  def close_page = File.write(File.join(fake, "close"), "")
  def screen_of(show) = show[:output].read.force_encoding("UTF-8")
  def page_url(name) = "file://#{File.join(fake, "#{name}.html")}"
  def pids = %w[daemon.pid page.pid helper.pid].filter_map { record(it)&.to_i }

  def bridge_pids(folder)
    Open3.capture2("pgrep", "-f", "page_bridge.mjs .*#{Regexp.escape(folder)}").first.lines.map(&:to_i)
  end

  requirement "talk は、show で報告のページを terminal-browser に出し、ページが閉じるまで終わらない" do
    it "常駐を起こしてページを開き、閉じたら終了コード0で終わり、起こした物を残さない" do
      show = start_show
      wait_for_page
      expect(record("url")).to eq page_url("first")
      expect(record("daemon.argv")).to eq "#{app}/browser/dist/main.js --daemon --use-mock-keychain"
      expect(Process.wait(show[:pid], Process::WNOHANG)).to be nil
      close_page
      expect(finish(show).exitstatus).to eq 0
      expect(pids.select { alive?(it) }).to eq []
    end
  end

  requirement "talk は、SIGTERM・SIGHUP・SIGINT で終わる時も、起こしたプロセスを1つも残さない" do
    it "どのシグナルでも、ページと常駐と action の常駐を止める" do
      %w[TERM HUP INT].each do |signal|
        FileUtils.rm_f(%w[page.pid daemon.pid helper.pid].map { File.join(fake, it) })
        show = start_show
        wait_for_page
        expect(turn(write_report("second")).exit_code).to eq 0
        expect(alive?(record("helper.pid").to_i)).to be true
        Process.kill(signal, show[:pid])
        expect(finish(show).exitstatus).to eq 128 + Signal.list.fetch(signal)
        wait_for { pids.none? { alive?(it) } }
      end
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

  requirement "talk は、ページを開けない場合、理由の1行と本文を出し、キーが押されるまで待つ" do
    it "キーが押されるまで終わらない" do
      show = start_show(write_report("bare", page: false))
      sleep 1
      expect(Process.wait(show[:pid], Process::WNOHANG)).to be nil
      show[:keys].write("x")
      expect(finish(show).exitstatus).to eq 1
      expect(screen_of(show)).to start_with("talk: この報告にはページがありません").and include("# 題 bare\n\n本文 bare")
    end
  end

  requirement "talk は、窓を閉じると、コメントのために起こしたプロセスを残さずに終わる" do
    it "ページを開くとコメントのプロセスが動き、閉じると止まる" do
      fake_cdp = sandbox.folder("fake-cdp")
      show = start_show(env: {
        "NODE_OPTIONS" => "--import=file://#{File.join(Sandbox::DOTFILES, 'harness/tools/talk/fake_cdp.mjs')}",
        "FAKE_CDP_DIR" => fake_cdp, "FAKE_CDP_URL" => page_url("first"),
      })
      wait_for_page
      wait_for { bridge_pids(fake).any? }
      log = File.join(fake_cdp, "log")
      wait_for { File.exist?(log) && File.read(log).include?("Page.addScriptToEvaluateOnNewDocument") }
      expect(File.read(log)).to include("Target.setAutoAttach")
      pids = bridge_pids(fake)
      close_page
      expect(finish(show).exitstatus).to eq 0
      wait_for { bridge_pids(fake).empty? }
      expect(pids.select { alive?(it) }).to eq []
    end
  end

  requirement "talk は、コメントのプロセスを起こせない場合、コメントのボタンを出さずに、ページを今と同じに開く" do
    it "node が無くても、ページを開き、閉じたら終了コード0で終わる" do
      show = start_show(env: { "PATH" => "/nonexistent" })
      wait_for_page
      expect(record("url")).to eq page_url("first")
      close_page
      expect(finish(show).exitstatus).to eq 0
    end
  end
end
