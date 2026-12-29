require "socket"
require "timeout"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "browser"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  let(:run_folder) { Dir.mktmpdir("talk-run-", "/tmp") }
  let(:talk_bin) { File.join(Sandbox::DOTFILES, "harness/tools/talk/talk") }
  let(:app) { sandbox.path("dist", Talk::Browser::VERSION) }
  let(:fake) { sandbox.folder("fake") }
  let(:report) { write_report("first") }
  let(:env) { { "TERMINAL_BROWSER_DIR" => sandbox.path("dist"), "TALK_RUN_DIR" => run_folder } }

  before { install_fake_terminal_browser }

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

  def fake_script(path, body)
    file = sandbox.write("dist/#{Talk::Browser::VERSION}/#{path}", <<~RUBY, executable: true)
      #!#{RbConfig.ruby}
      require "json"
      require "socket"
      FAKE = #{fake.dump}
      APP = #{app.dump}
      def record(name, text) = File.write(File.join(FAKE, name), text)
      def recorded?(name) = File.exist?(File.join(FAKE, name))
      def record_setup(name)
        file = File.join(ENV.fetch("XDG_STATE_HOME"), "terminal-browser/setup-version")
        record(name, File.exist?(file) ? File.read(file) : "")
      end
      #{body}
    RUBY
    file
  end

  def install_fake_terminal_browser
    fake_script("electron/terminal-browser.app/Contents/MacOS/terminal-browser", <<~'RUBY')
      exit 1 if recorded?("daemon_fails")
      folder = File.join(ENV.fetch("XDG_RUNTIME_DIR"), "terminal-browser-fake")
      Dir.mkdir(folder) unless File.directory?(folder)
      path = File.join(folder, "daemon.sock")
      File.delete(path) if File.exist?(path)
      server = UNIXServer.new(path)
      record("daemon.pid", Process.pid.to_s)
      record("daemon.argv", ARGV.join(" "))
      record_setup("daemon.setup")
      at_exit { File.delete(path) }
      trap("TERM") do
        record("stopping", "")
        sleep 1 if recorded?("slow_stop")
        exit
      end
      loop { server.accept.close }
    RUBY
    fake_script("bin/terminal-browser", <<~'RUBY')
      File.open(File.join(FAKE, "calls"), "a") { it.puts({ "argv" => ARGV, "env" => ENV.to_h }.to_json) }
      socket = File.join(ENV.fetch("XDG_RUNTIME_DIR"), "terminal-browser-fake/daemon.sock")
      case ARGV.first
      when "open"
        record("url", ARGV[1])
        record_setup("page.setup")
        record("page.pid", Process.pid.to_s)
        sleep 0.02 until recorded?("close")
      when "ls"
        tabs = recorded?("url") ? [{ "url" => File.read(File.join(FAKE, "url")) }] : []
        puts JSON.generate("browsers" => [{ "key" => "1-1", "socket" => socket, "tabs" => [] }, { "key" => "2-1", "socket" => socket, "tabs" => tabs }])
      when "action"
        if ARGV[1] != "done"
          record("url", ARGV.last)
          helper = File.join(APP, "agent-browser/bin/agent-browser")
          pid = spawn(["/bin/sleep", helper], "30", %i[out err] => File::NULL, pgroup: true)
          record("helper.pid", pid.to_s)
        end
      end
    RUBY
  end

  def write_report(name, page: true)
    File.write(File.join(fake, "#{name}.html"), "<p>#{name}</p>") if page
    file = File.join(fake, "#{name}.json")
    File.write(file, JSON.generate("title" => "題 #{name}", "body" => "本文 #{name}", "page" => ("#{name}.html" if page)))
    file
  end

  def start_show(path = report, *options)
    input, keys = IO.pipe
    output, screen = IO.pipe
    pid = spawn({ **ENV.to_h.slice("HOME"), **env }, talk_bin, "show", path, *options, in: input, out: screen, err: screen)
    [input, screen].each(&:close)
    (@started ||= []) << pid
    { pid:, keys:, output: }
  end

  def turn(path) = sandbox.run([talk_bin, "turn", path], env: env.merge("HC_TERMINAL_ID" => "T1", "TERM_PROGRAM" => "ghostty"))

  def wait_for(seconds = 8) = Timeout.timeout(seconds) { sleep 0.02 until yield }
  def wait_for_page = wait_for { record("page.pid") }
  def finish(show) = Timeout.timeout(10) { Process.wait2(show[:pid]).last }
  def close_page = File.write(File.join(fake, "close"), "")
  def screen_of(show) = show[:output].read.force_encoding("UTF-8")
  def page_url(name) = "file://#{File.join(fake, "#{name}.html")}"
  def pids = %w[daemon.pid page.pid helper.pid].filter_map { record(it)&.to_i }

  def refused_show(path = report)
    show = start_show(path)
    show[:keys].write("x")
    expect(finish(show).exitstatus).to eq 1
    screen_of(show)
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

  requirement "talk は、後片付けの途中でシグナルが届いた場合も、起こしたプロセスを残さない" do
    it "閉じた後、常駐の終了を待っている間の SIGHUP で打ち切らない" do
      File.write(File.join(fake, "slow_stop"), "")
      show = start_show
      wait_for_page
      expect(turn(write_report("second")).exit_code).to eq 0
      close_page
      wait_for { record("stopping") }
      Process.kill("HUP", show[:pid])
      expect(finish(show).exitstatus).to eq 128 + Signal.list.fetch("HUP")
      wait_for { pids.none? { alive?(it) } }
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

  requirement "talk は、show と turn に --question と番号を渡すと、ページの URL の最後に番号を付ける" do
    it "show は開く URL に、turn は替える URL に付け、番号が無ければ付けない" do
      show = start_show(report, "--question", "2")
      wait_for_page
      expect(record("url")).to eq "#{page_url('first')}#talk-question-2"
      talk_turn = ->(*options) { sandbox.run([talk_bin, "turn", report, *options], env:) }
      expect(talk_turn.("--question", "0").exit_code).to eq 0
      expect(record("url")).to eq "#{page_url('first')}#talk-question-0"
      expect(talk_turn.().exit_code).to eq 0
      expect(record("url")).to eq page_url("first")
      close_page
      expect(finish(show).exitstatus).to eq 0
    end
  end

  requirement "talk は、--question の後が0以上の整数でない場合、使い方を伝えて断る" do
    it "show と turn のどちらも、terminal-browser を呼ばずに終了コード1で終わる" do
      %w[show turn].product([["--question"], ["--question", "-1"], ["--question", "a"], ["--question", "1", "x"], ["1"]]).each do |command, options|
        result = sandbox.run([talk_bin, command, report, *options], env:)
        expect([result.exit_code, result.stderr]).to eq([1, "talk: usage: talk show|turn report.json [--question number] (number is 0 or more, talk --help)\n"]), options.join(" ")
      end
      expect(record("calls")).to be nil
    end
  end

  requirement "talk は、開いているページが無い場合と報告にページが無い場合、turn を断る" do
    it "理由を出して終了コード1で終わり、terminal-browser を呼ばない" do
      nothing_open = turn(report)
      expect([nothing_open.exit_code, nothing_open.stderr]).to eq [1, "talk: 開いているページがありません\n"]
      no_page = turn(write_report("bare", page: false))
      expect([no_page.exit_code, no_page.stderr]).to eq [1, "talk: この報告にはページがありません: #{File.join(fake, 'bare.json')}\n"]
      expect(record("calls")).to be nil
    end
  end

  requirement "talk は、前の show がまだ終わっていない場合、2秒まで待ってから自分のページを開く" do
    it "2秒の内に終われば開く" do
      File.open(File.join(run_folder, "show.lock"), File::RDWR | File::CREAT) do |lock|
        lock.flock(File::LOCK_EX)
        show = start_show
        sleep 0.8
        expect(record("page.pid")).to be nil
        lock.flock(File::LOCK_UN)
        wait_for_page
        close_page
        expect(finish(show).exitstatus).to eq 0
      end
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

    it "terminal-browser が無ければ、入れるコマンドを伝える" do
      FileUtils.rm_rf(app)
      expect(refused_show).to include("mise run terminal-browser", "本文 first")
    end

    it "常駐が起きなければ伝える" do
      File.write(File.join(fake, "daemon_fails"), "")
      expect(refused_show).to include("起きません", "本文 first")
    end

    it "常駐がもう動いていれば伝え、次の常駐を起こさない" do
      folder = File.join(run_folder, "terminal-browser-fake")
      Dir.mkdir(folder)
      UNIXServer.open(File.join(folder, "daemon.sock")) do
        expect(refused_show).to include("もう動いています", "本文 first")
      end
      expect(record("daemon.pid")).to be nil
    end

    it "2秒待っても前の show が終わらなければ伝え、常駐を起こさない" do
      File.open(File.join(run_folder, "show.lock"), File::RDWR | File::CREAT) do |lock|
        lock.flock(File::LOCK_EX)
        expect(refused_show).to include("前の talk show が終わりません", "本文 first")
      end
      expect(record("daemon.pid")).to be nil
    end
  end

  requirement "ページを開けない場合、talk は、show で .md の中身を出す" do
    it "JSON の題と本文でなく、隣の .md を出す" do
      File.write(File.join(fake, "bare.md"), "# 全文\n\n図の中身も\n")
      output = refused_show(write_report("bare", page: false))
      expect(output).to include("# 全文", "図の中身も")
      expect(output).not_to include("本文 bare")
    end
  end

  requirement "talk は、show と turn で、skills の置き場にリンクを作らない" do
    it "常駐とページを起こす時点で、初回の設定を済んだことにする記録が talk だけの置き場にある" do
      show = start_show
      wait_for_page
      turn(write_report("second"))
      close_page
      finish(show)
      home = File.join(ENV.fetch("HOME"), ".cache/talk/terminal-browser")
      expect([record("daemon.setup"), record("page.setup")]).to eq ["v#{Talk::Browser::VERSION} #{app}\n"] * 2
      environments = File.readlines(File.join(fake, "calls")).map { JSON.parse(it)["env"] }
      expect(environments.map { it.values_at("XDG_STATE_HOME", "TERMINAL_BROWSER_DIST_ROOT") }.uniq).to eq [["#{home}/state", app]]
    end
  end

  requirement "talk は、入れる処理と同じ版の terminal-browser を起こす" do
    it "scripts/terminal_browser.rb の版と一致する" do
      installer = File.read(File.join(Sandbox::DOTFILES, "scripts/terminal_browser.rb"))
      expect(installer).to include(%(VERSION = "#{Talk::Browser::VERSION}"))
    end
  end
end
