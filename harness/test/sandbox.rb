require "fileutils"
require "json"
require "open3"
require "tmpdir"

class Sandbox
  DOTFILES = File.expand_path("../..", __dir__)
  GIT_IDENTITY = {
    "GIT_AUTHOR_NAME" => "t",
    "GIT_AUTHOR_EMAIL" => "t@example.com",
    "GIT_COMMITTER_NAME" => "t",
    "GIT_COMMITTER_EMAIL" => "t@example.com",
  }

  # 本物の herdr（ユーザーの画面）に届く道具。bin の先頭に、何も返さず失敗する偽物を最初から置く。
  # 試験が使うときは fake_command で置き換える。「無い」ことを確かめるときは、bin の入らない PATH を渡す
  REAL_HERDR_COMMANDS = %w[herdr-app hc]

  FAKE_TOKEN = "gh" + "p_" + "aB3dE5gH7jK9mN1pQ3sT5vW7yZ9bC1dE3fG5"

  NO_LOCALE = %w[LANG LC_ALL LC_CTYPE].to_h { [it, nil] }

  Run = Data.define(:stdout, :stderr, :exit_code) do
    def success? = exit_code.zero?
    def output = stdout + stderr
    def json = stdout.empty? ? nil : JSON.parse(stdout)
  end

  FAKE_COMMAND = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = File.dirname(__FILE__)
  NAME = File.basename(__FILE__)
  CALLS_FILE = File.join(BIN, "#{NAME}.calls")
  SCRIPT = JSON.parse(File.read(File.join(BIN, "#{NAME}.json")))

  def reply_matching_the_most_leading_words(argv)
    words = argv.dup
    words.pop until words.empty? || SCRIPT["replies"].key?(words.join(" "))
    SCRIPT["replies"].fetch(words.join(" "), "")
  end

  def switch_file(switch) = File.join(BIN, "..", "switches", switch)
  def switched_on?(switch) = File.exist?(switch_file(switch))
  def switch_on(switch) = File.write(switch_file(switch), "")
  def switch_off(switch) = File.delete(switch_file(switch))
  def calls_so_far = File.readlines(CALLS_FILE).size

  File.open(CALLS_FILE, "a") { it.puts({ "argv" => ARGV, "cwd" => Dir.pwd }.to_json) }
  print reply_matching_the_most_leading_words(ARGV)
  if SCRIPT["reads_input"]
    input = STDIN.read
    File.write(File.join(BIN, "#{NAME}.input"), input)
    exit 130 unless SCRIPT["picks"]
    print input.lines.find { it.include?(SCRIPT["picks"]) }
  end
RUBY

  # 理由: 偽物の答えの包みが本物とずれると、AskAi の読み方が偽物にだけ合って通ってしまう。本物と同じ包みで返す
  FAKE_CLAUDE = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    require "json"
    prompt = STDIN.read
    roles = JSON.parse(File.read("#{__FILE__}.roles"))
    role = roles.find { |marker, _| prompt.include?(marker) }&.last or exit 3
    folder = File.join(__dir__, "..", "ai")
    File.write(File.join(folder, "#{role}.prompt"), prompt)
    if File.exist?(File.join(folder, "#{role}.fail"))
      warn File.read(File.join(folder, "#{role}.fail"))
      exit 1
    end
    sleep 10 if File.exist?(File.join(folder, "#{role}.slow"))
    reply = File.read(File.join(folder, "#{role}.json"))
    answer = JSON.parse(reply) rescue nil
    if answer.is_a?(Hash) && !answer.key?("structured_output")
      print JSON.generate("type" => "result", "subtype" => "success", "is_error" => false, "result" => "", "structured_output" => answer)
    else
      print reply
    end
  RUBY

  # 理由: 例が起こす子プロセスが、本物のホームフォルダ（~/.config など）を書き換えないようにする。HOME の下の置き場は、例が自分で使う home とぶつからない名前にする
  HOME_FOLDERS = { "HOME" => ".sandbox-home", "XDG_CONFIG_HOME" => ".sandbox-home/config", "XDG_CACHE_HOME" => ".sandbox-home/cache",
                   "XDG_DATA_HOME" => ".sandbox-home/data", "XDG_STATE_HOME" => ".sandbox-home/state" }

  # 理由: 本物の nvim の設定とプラグインを読む例だけが、読む場所（設定とデータ）を本物に戻して使う。書く場所（HOME・キャッシュ・状態）は一時フォルダのまま
  READ_ONLY_HOMES = %w[XDG_CONFIG_HOME XDG_DATA_HOME].to_h { [it, ENV.fetch(it) { File.join(Dir.home, { "XDG_CONFIG_HOME" => ".config", "XDG_DATA_HOME" => ".local/share" }.fetch(it)) }] }

  attr_reader :root

  def initialize
    @created_at = now
    @root = File.realpath(Dir.mktmpdir("dotfiles-test-"))
    FileUtils.mkdir_p([path("bin"), path("switches")])
    REAL_HERDR_COMMANDS.each { fake_command(it, exit_code: 1) }
    replace_home
  end

  def cleanup
    stop_leftover_processes
    restore_home
    FileUtils.rm_rf(@root)
  end

  def path(*parts) = File.join(@root, *parts)

  def folder(*parts)
    FileUtils.mkdir_p(path(*parts))
    path(*parts)
  end

  def write(relative, text, executable: false)
    file = path(relative)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text)
    File.chmod(0o755, file) if executable
    file
  end

  def read(relative) = File.read(path(relative))

  def copy_test_runner
    %w[run spec_helper.rb requirement_sentence.rb Gemfile Gemfile.lock].each do |file|
      write("harness/test/#{file}", File.read(File.join(DOTFILES, "harness/test", file)), executable: file == "run")
    end
  end

  def fake_command(name, replies: {}, exit_code: 0, reads_input: false, picks: nil, then_ruby: "")
    write("bin/#{name}", "#{FAKE_COMMAND}#{then_ruby}\nexit #{exit_code}\n", executable: true)
    write("bin/#{name}.json", { "replies" => replies, "reads_input" => reads_input, "picks" => picks }.to_json)
  end

  # 例: roles が { "# 役: 初見レビュー" => "first" } なら、渡された文に「# 役: 初見レビュー」があれば ai/first.json を返す
  def fake_claude(name = "claude", roles:)
    write("bin/#{name}", FAKE_CLAUDE, executable: true)
    write("bin/#{name}.roles", roles.to_json)
    folder("ai")
  end

  def switch_on(switch) = write("switches/#{switch}", "")
  def calls(name) = recorded_calls(name).map { it["argv"] }
  def call_folders(name) = recorded_calls(name).map { it["cwd"] }
  def input(name) = File.exist?(path("bin/#{name}.input")) ? read("bin/#{name}.input") : ""

  def git(dir, *args, env: {})
    out, err, status = Open3.capture3(GIT_IDENTITY.merge(env), "git", *args, chdir: dir)
    raise "git #{args.join(' ')} failed: #{err}" unless status.success?
    out.strip
  end

  def git_repository(*parts)
    git(folder(*parts), "init", "-q", "-b", "main")
    path(*parts)
  end

  def run_ruby(file, *args, input: nil, env: {}) = run([RbConfig.ruby, file, *args], input:, env:)

  def run(command, env: {}, chdir: @root, input: nil)
    env = GIT_IDENTITY.merge("PATH" => "#{path('bin')}:#{ENV['PATH']}").merge(env)
    out, err, status = Open3.capture3(env, *command, chdir:, stdin_data: input.to_s)
    Run.new(out, err, status.exitstatus)
  end

  private

  def replace_home
    @saved_home = HOME_FOLDERS.keys.to_h { [it, ENV[it]] }
    HOME_FOLDERS.each { |name, relative| ENV[name] = folder(relative) }
  end

  def restore_home = @saved_home&.each { |name, value| ENV[name] = value }

  # 理由: 例が起こしたプロセスが、一時フォルダのファイルを開いたまま、または一時フォルダの名前を引数に持ったまま残るのを止める。TERM を無視する物は KILL で止める
  def stop_leftover_processes
    2.times do |round|
      pids = leftover_pids
      break if pids.empty?
      Process.kill(round.zero? ? "TERM" : "KILL", *pids) rescue nil
      sleep 0.2
    end
  end

  # 理由: lsof +D を全部のプロセスに掛けると重いので、sandbox を作った後に始まったプロセスだけを渡す。例が起こしたプロセスは、必ず後に始まる
  def leftover_pids
    listed, = Open3.capture2("ps", "-axo", "pid=,etime=,command=")
    processes = listed.lines.map { it.strip.split(" ", 3) }
    by_command = processes.filter_map { |pid, _, command| pid.to_i if command&.include?(@root) }
    (by_command + pids_holding_files(processes)).uniq - [Process.pid]
  end

  def pids_holding_files(processes)
    # 理由: etime は秒の切り捨てで、時計の進み方も now と少しずれるので、5秒の幅を足す
    age_limit = now - @created_at + 5
    young = processes.filter_map { |pid, etime, _| pid if seconds(etime) <= age_limit }
    opened, = Open3.capture2("lsof", "-t", "-a", "-p", young.join(","), "+D", @root, err: File::NULL)
    opened.split.map(&:to_i)
  end

  # 例: ps の etime は [[日-]時:]分:秒
  def seconds(etime) = etime.split(/[-:]/).map(&:to_i).reverse.zip([1, 60, 3600, 86400]).sum { |number, unit| number * unit }
  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def recorded_calls(name)
    file = path("bin/#{name}.calls")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it) } : []
  end
end
