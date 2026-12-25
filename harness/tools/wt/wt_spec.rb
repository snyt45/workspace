require "pty"
require "socket"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

class WtWorld < Sandbox
  WT = File.join(DOTFILES, "harness/tools/wt/wt")
  HC_BG = File.join(DOTFILES, "harness/tools/wt/hc-bg/hc-bg")
  WT_ZSH = File.join(DOTFILES, "zsh/.zshrc.d/wt.zsh")

  attr_reader :main

  def initialize
    super
    @servers = []
    @taken = []
    File.symlink(WT, path("bin/wt"))
    File.symlink(HC_BG, path("bin/hc-bg"))
    @main = git_repository("repo")
    git(@main, "commit", "-q", "--allow-empty", "-m", "first")
  end

  def cleanup
    @servers.each(&:close)
    super
  end

  def recipe(text) = write("repo/.wt.sh", text)

  def wt(*args, env: {}, chdir: main)
    run([path("bin/wt"), *args], env: { "HC_TERMINAL_ID" => nil }.merge(env), chdir:)
  end

  def zsh(script) = run(["zsh", "-f", "-c", "compdef() {}; source #{WT_ZSH}; #{script}"], env: { "HC_TERMINAL_ID" => nil }, chdir: main)

  def herdr_calls = calls("herdr-app").reject { it == ["ls"] }

  def free_ports(count)
    loop do
      base = rand(20_000..45_000)
      ports = (base...(base + count)).to_a
      next if (ports & @taken).any?
      opened = ports.map { TCPServer.new("127.0.0.1", it) rescue nil }
      next opened.compact.each(&:close) unless opened.all?
      opened.each(&:close)
      return @taken.concat(ports).last(count)
    end
  end

  def listen(port) = @servers << TCPServer.new("127.0.0.1", port)

  def add_origin
    git(root, "init", "-q", "--bare", "-b", "main", path("origin.git"))
    git(@main, "remote", "add", "origin", path("origin.git"))
    git(@main, "push", "-q", "origin", "main")
    git(@main, "remote", "set-head", "origin", "main")
  end

  def wt_on_a_terminal(*args)
    PTY.open do |screen, wt_stderr|
      env = GIT_IDENTITY.merge("HC_TERMINAL_ID" => nil, "PATH" => "#{path('bin')}:#{ENV['PATH']}")
      stdout, status = Open3.capture2(env, path("bin/wt"), *args, chdir: @main, err: wt_stderr)
      Run.new(stdout, screen.read_nonblock(65_536), status.exitstatus)
    end
  end
end

RSpec.part do
  let(:sandbox) { WtWorld.new }
  after { sandbox.cleanup }

  requirement "wt は、new で worktree を作り、ブランチ・フォルダ・ログの場所を JSON で出す" do
    it "feat/x の JSON は、main の隣の worktrees/repo/feat-x と、git の中の wt.log を出す" do
      result = sandbox.wt("new", "feat/x")
      expect(result).to be_success, result.output
      expect(result.json).to eq(
        "branch" => "feat/x",
        "path" => sandbox.path("worktrees/repo/feat-x"),
        "wt_log" => sandbox.path("repo/.git/worktrees/feat-x/wt.log"),
      )
    end
  end

  requirement "wt は、new と rm で .wt.sh の関数を worktree のフォルダで順に呼び、無い関数は飛ばす" do
    it "4つの関数が今のブランチを書き、new で prepare・start、rm で stop・cleanup の順になり、wt_start だけの時は飛ばす" do
      sandbox.recipe(<<~SH)
        wt_prepare() { echo "wt_prepare $(git branch --show-current)" >> "$(wt main)/ran.log"; }
        wt_start() { echo "wt_start $(git branch --show-current)" >> "$(wt main)/ran.log"; }
        wt_stop() { echo "wt_stop $(git branch --show-current)" >> "$(wt main)/ran.log"; }
        wt_cleanup() { echo "wt_cleanup $(git branch --show-current)" >> "$(wt main)/ran.log"; }
      SH
      created = sandbox.wt("new", "feat/x")
      expect(created).to be_success, created.output
      expect(sandbox.read("repo/ran.log").lines(chomp: true)).to eq ["wt_prepare feat/x", "wt_start feat/x"]
      File.delete(sandbox.path("repo/ran.log"))
      removed = sandbox.wt("rm", "feat/x")
      expect(removed).to be_success, removed.output
      expect(sandbox.read("repo/ran.log").lines(chomp: true)).to eq ["wt_stop feat/x", "wt_cleanup feat/x"]
      File.delete(sandbox.path("repo/ran.log"))
      sandbox.recipe('wt_start() { echo "wt_start $(git branch --show-current)" >> "$(wt main)/ran.log"; }' + "\n")
      expect(sandbox.wt("new", "feat/y")).to be_success
      expect(sandbox.wt("rm", "feat/y")).to be_success
      expect(sandbox.read("repo/ran.log").lines(chomp: true)).to eq ["wt_start feat/y"]
    end
  end

  requirement "wt は、start と stop で main でも worktree でも対応する関数だけを呼び、start は JSON を出す" do
    it "main と worktree のそれぞれで wt_start か wt_stop だけが呼ばれ、start は今の worktree を JSON で出す" do
      sandbox.recipe(<<~SH)
        wt_start() { echo "start $(git branch --show-current)" >> "$(wt main)/ran.log"; }
        wt_stop() { echo "stop $(git branch --show-current)" >> "$(wt main)/ran.log"; }
      SH
      expect(sandbox.wt("new", "feat/x")).to be_success
      File.delete(sandbox.path("repo/ran.log"))
      started = sandbox.wt("start")
      expect(started.json).to include("branch" => "main", "main" => true)
      expect(sandbox.wt("stop", "main")).to be_success
      worktree = sandbox.path("worktrees/repo/feat-x")
      in_worktree = sandbox.wt("start", "feat/x", chdir: worktree)
      expect(in_worktree.json["branch"]).to eq "feat/x"
      expect(in_worktree.json).not_to have_key("main")
      expect(sandbox.wt("stop", chdir: worktree)).to be_success
      expect(sandbox.read("repo/ran.log").lines(chomp: true)).to eq ["start main", "stop main", "start feat/x", "stop feat/x"]
    end
  end

  requirement "wt は、wt info で足した値を new と start の JSON と ls に出す" do
    it "worktree の wt_prepare と main の wt_start が足した値が、それぞれの JSON と ls に入る" do
      sandbox.recipe(<<~SH)
        wt_prepare() { wt info url=http://localhost:3000; }
        wt_start() { if [ "$(git branch --show-current)" = main ]; then wt info api=http://api.localhost; fi; }
      SH
      created = sandbox.wt("new", "feat/x")
      expect(created.json["url"]).to eq "http://localhost:3000"
      expect(sandbox.wt("ls").json.find { it["branch"] == "feat/x" }["url"]).to eq "http://localhost:3000"
      started = sandbox.wt("start")
      expect(started.json["api"]).to eq "http://api.localhost"
      expect(sandbox.wt("ls").json.find { it["branch"] == "main" }["api"]).to eq "http://api.localhost"
    end
  end

  requirement "LANG の無い環境でも、wt は、日本語の値を読み書きする" do
    it "LANG・LC_ALL・LC_CTYPE が無くても、wt info で足した日本語の値が ls の JSON にそのまま出る" do
      env = Sandbox::NO_LOCALE
      added = sandbox.wt("info", "note=日本語の値", env:)
      expect(added).to be_success, added.output
      listed = sandbox.wt("ls", env:)
      expect(listed).to be_success, listed.output
      expect(listed.json.first["note"]).to eq "日本語の値"
    end
  end

  requirement "wt は、ls で main を先頭に worktree を並べ、path でブランチのフォルダを出す" do
    it "main だけなら main の1件で、worktree を作ると main の次に並び、path は main とブランチのフォルダを出す" do
      only = sandbox.wt("ls").json
      expect(only.map { it["branch"] }).to eq ["main"]
      expect(only.first).to include("main" => true, "path" => sandbox.main)
      expect(sandbox.wt("new", "feat/x")).to be_success
      worktree = sandbox.path("worktrees/repo/feat-x")
      expect(sandbox.wt("ls", chdir: worktree).json.map { it["branch"] }).to eq ["main", "feat/x"]
      expect(sandbox.wt("path", "feat/x").stdout.strip).to eq worktree
      expect(sandbox.wt("path", "main").stdout.strip).to eq sandbox.main
    end
  end

  requirement "wt は、wt info のポートの待ち受けで、ls の state を running・partial・stopped にする" do
    it "info が無ければ state は無く、全部止まっていれば stopped、一部なら partial、全部なら running になる" do
      expect(sandbox.wt("ls").json.first).not_to have_key("state")
      a, b = sandbox.free_ports(2)
      expect(sandbox.wt("info", "local=http://localhost:#{a}", "redis=localhost:#{b}")).to be_success
      expect(sandbox.wt("ls").json.first["state"]).to eq "stopped"
      sandbox.listen(a)
      partial = sandbox.wt("ls").json.first
      expect(partial["state"]).to eq "partial"
      expect(partial["down"]).to eq ["redis=localhost:#{b}"]
      sandbox.listen(b)
      expect(sandbox.wt("ls").json.first["state"]).to eq "running"
    end
  end

  requirement "wt は、name で今の worktree の名前を、小文字・数字・- の24文字以内で出す" do
    it "main は main、feat/Foo_bar の下のフォルダでは feat-foo-bar、長いブランチは24文字で切る" do
      expect(sandbox.wt("name").stdout.strip).to eq "main"
      expect(sandbox.wt("new", "feat/Foo_bar")).to be_success
      inside = File.join(sandbox.path("worktrees/repo/feat-Foo_bar"), "sub")
      FileUtils.mkdir_p(inside)
      expect(sandbox.wt("name", chdir: inside).stdout.strip).to eq "feat-foo-bar"
      expect(sandbox.wt("new", "feat/a-very-long-branch-name-for-names")).to be_success
      long = sandbox.path("worktrees/repo/feat-a-very-long-branch-name-for-names")
      expect(sandbox.wt("name", chdir: long).stdout.strip).to eq "feat-a-very-long-branch-"
    end
  end

  requirement "wt は、copy-from-main で main の物を写し、無い物を飛ばして知らせ、main では断る" do
    it "main だけにある物を写し、無い物はログに残し、main で打つと断る" do
      %w[.claude/tracked .claude/local .env apps/web/.env.local vendor/lib/a].each { sandbox.write("repo/#{it}", "x\n") }
      sandbox.recipe("wt_prepare() { wt copy-from-main .env apps/web/.env.local vendor .claude no-such-file; }\n")
      refused = sandbox.wt("copy-from-main", ".env")
      expect(refused.exit_code).to eq 1
      expect(sandbox.wt("new", "feat/x")).to be_success
      folder = sandbox.path("worktrees/repo/feat-x")
      copied = Dir.glob("#{folder}/**/*", File::FNM_DOTMATCH).select { File.file?(it) }.map { it.delete_prefix("#{folder}/") }.reject { it == ".git" }.sort
      expect(copied).to eq %w[.claude/local .claude/tracked .env apps/web/.env.local vendor/lib/a]
      log = File.read(sandbox.path("repo/.git/worktrees/feat-x/wt.log"))
      expect(log).to include "wt: skipped no-such-file: not in the main checkout"
    end
  end

  requirement "wt は、PATH に置き場が無くても、.wt.sh から wt と hc-bg を呼べるようにする" do
    it "PATH が /usr/bin:/bin でも、wt_prepare が wt と hc-bg の場所を見つけられる" do
      sandbox.recipe(<<~'SH')
        wt_prepare() { wt info "found=$(command -v wt) $(command -v hc-bg)"; }
      SH
      result = sandbox.run([sandbox.path("bin/wt"), "new", "feat/x"], env: { "HC_TERMINAL_ID" => nil, "PATH" => "/usr/bin:/bin" }, chdir: sandbox.main)
      expect(result).to be_success, result.output
      expect(result.json["found"]).to eq "#{sandbox.path('bin/wt')} #{sandbox.path('bin/hc-bg')}"
    end
  end

  requirement "wt は、ブランチかフォルダ名がぶつかる new で、何も作らずに止まる" do
    it "同じブランチか同じフォルダ名の new は止まり、知らないブランチの feat-x は作られない" do
      expect(sandbox.wt("new", "feat/x")).to be_success
      expect(sandbox.wt("new", "feat/x").exit_code).to eq 1
      expect(sandbox.wt("new", "feat-x").exit_code).to eq 1
      expect(sandbox.git(sandbox.main, "branch", "--list", "feat-x")).to eq ""
    end
  end

  requirement "wt は、知らないブランチ・git の外・引数違いでは、使い方か理由を出して止まる" do
    it "知らないブランチの start、git の外の ls、引数違いの new・不明なコマンドは exit 1 になる" do
      nope = sandbox.wt("start", "nope")
      expect([nope.exit_code, nope.stderr]).to match([1, include("no worktree for branch nope")])
      outside = sandbox.run([sandbox.path("bin/wt"), "ls"], env: { "HC_TERMINAL_ID" => nil }, chdir: sandbox.root)
      expect([outside.exit_code, outside.stderr.strip]).to eq [1, "wt: run this inside a git repository"]
      usage = sandbox.wt("new")
      expect([usage.exit_code, usage.stderr.strip]).to eq [1, "wt: usage: wt new <branch>"]
      unknown = sandbox.wt("nonsense")
      expect([unknown.exit_code, unknown.stderr.strip]).to eq [1, "wt: usage: wt new|rm|start|stop|ls|path|copy-from-main|info|main|name|free-port ... (see wt --help)"]
    end
  end

  requirement "wt は、free-port で、ほかの worktree の info と待ち受け中のポートを飛ばし、自分の info は飛ばさない" do
    it "別の worktree が info に書いたポートと待ち受け中のポートを飛ばし、同じ worktree からは自分のポートを選ぶ" do
      a, b, c, d = sandbox.free_ports(4)
      sandbox.recipe("wt_prepare() { wt info local=http://localhost:#{a} db=localhost:#{b}; }\n")
      sandbox.listen(c)
      expect(sandbox.wt("new", "feat/x")).to be_success
      expect(sandbox.wt("free-port", a.to_s).stdout.strip).to eq d.to_s
      worktree = sandbox.path("worktrees/repo/feat-x")
      expect(sandbox.wt("free-port", a.to_s, chdir: worktree).stdout.strip).to eq a.to_s
      expect(sandbox.wt("free-port", c.to_s).stdout.strip).to eq d.to_s
    end
  end

  requirement "wt は、new で origin の既定ブランチと手元の同じ名のブランチの進んでいる方を起点にする" do
    it "手元が進んでいれば手元から、origin が進んでいれば origin から、食い違えば知らせて origin から始める" do
      sandbox.add_origin
      first = sandbox.git(sandbox.main, "rev-parse", "HEAD")
      sandbox.git(sandbox.main, "commit", "-q", "--allow-empty", "-m", "local only")
      expect(sandbox.wt("new", "feat/a")).to be_success
      expect(sandbox.git(sandbox.path("worktrees/repo/feat-a"), "log", "-1", "--format=%s")).to eq "local only"
      sandbox.git(sandbox.main, "reset", "-q", "--hard", first)
      sandbox.git(sandbox.main, "commit", "-q", "--allow-empty", "-m", "on origin")
      sandbox.git(sandbox.main, "push", "-q", "origin", "main")
      sandbox.git(sandbox.main, "reset", "-q", "--hard", first)
      expect(sandbox.wt("new", "feat/b")).to be_success
      expect(sandbox.git(sandbox.path("worktrees/repo/feat-b"), "log", "-1", "--format=%s")).to eq "on origin"
      sandbox.git(sandbox.main, "commit", "-q", "--allow-empty", "-m", "local only")
      diverged = sandbox.wt("new", "feat/c")
      expect(diverged.stderr).to include "main and origin/main each have commits the other lacks: starting from origin/main"
      expect(sandbox.git(sandbox.path("worktrees/repo/feat-c"), "log", "-1", "--format=%s")).to eq "on origin"
    end
  end

  requirement "wt は、rm で、失うコミットも未コミットの変更も無ければ、worktree とブランチを消す" do
    it "作っただけの worktree を消すと、フォルダもブランチも残らない" do
      expect(sandbox.wt("new", "feat/x")).to be_success
      expect(sandbox.wt("rm", "feat/x")).to be_success
      expect(File.exist?(sandbox.path("worktrees/repo/feat-x"))).to be false
      expect(sandbox.git(sandbox.main, "branch", "--list", "feat/x")).to eq ""
    end
  end

  requirement "wt は、rm で、ほかに無いコミットがあるブランチを残して知らせる" do
    it "worktree でコミットしてから rm すると、フォルダは消え、ブランチは残って知らせる" do
      expect(sandbox.wt("new", "feat/x")).to be_success
      sandbox.git(sandbox.path("worktrees/repo/feat-x"), "commit", "-q", "--allow-empty", "-m", "only here")
      removed = sandbox.wt("rm", "feat/x")
      expect(removed).to be_success, removed.output
      expect(removed.stderr).to include "kept branch feat/x: it has commits that exist nowhere else"
      expect(File.exist?(sandbox.path("worktrees/repo/feat-x"))).to be false
      expect(sandbox.git(sandbox.main, "branch", "--list", "feat/x")).to include "feat/x"
    end
  end

  requirement "wt は、rm で、未コミットの変更があると断り、-f なら消す" do
    it "変更があると rm は exit 1 でフォルダを残し、-f なら変更ごと消してブランチも消す" do
      expect(sandbox.wt("new", "feat/x")).to be_success
      folder = sandbox.path("worktrees/repo/feat-x")
      sandbox.write("worktrees/repo/feat-x/dirty.txt", "x\n")
      refused = sandbox.wt("rm", "feat/x")
      expect(refused.exit_code).to eq 1
      expect(File.exist?(folder)).to be true
      expect(sandbox.wt("rm", "-f", "feat/x")).to be_success
      expect(File.exist?(folder)).to be false
      expect(sandbox.git(sandbox.main, "branch", "--list", "feat/x")).to eq ""
    end
  end

  requirement "wt は、rm で、main のブランチを断り、main を消さない" do
    it "main を -f 付きで消そうとしても exit 1 で、main のブランチとフォルダは残る" do
      refused = sandbox.wt("rm", "-f", "main")
      expect(refused.exit_code).to eq 1
      expect(Dir.exist?(sandbox.main)).to be true
      expect(sandbox.git(sandbox.main, "branch", "--list", "main")).to include "main"
    end
  end

  requirement "wt は、herdr の中で new すると、フォーカスを動かさずに space を開き、JSON だけを出す" do
    it "HC_TERMINAL_ID があり herdr-app が PATH にあれば space.new を --focus false で呼び、標準出力は JSON だけになる" do
      sandbox.fake_command("herdr-app", replies: { "ls" => { "spaces" => [] }.to_json })
      created = sandbox.wt("new", "feat/x", env: { "HC_TERMINAL_ID" => "t1" })
      expect(created).to be_success, created.output
      expect(created.stdout.strip).to start_with("{\n")
      expect(created.json["branch"]).to eq "feat/x"
      expect(sandbox.herdr_calls).to eq [["do", "space.new", "--name", "feat/x", "--folder", sandbox.path("worktrees/repo/feat-x"), "--focus", "false"]]
    end
  end

  requirement "wt は、herdr の中で rm すると、消す worktree の space だけを閉じる" do
    it "ローカルの同じフォルダの space を閉じ、main や別のマシンの space には触らない" do
      folder = sandbox.path("worktrees/repo/feat-x")
      sandbox.fake_command("herdr-app", replies: { "ls" => { "spaces" => [
        { "id" => "sp-task", "folder" => folder },
        { "id" => "sp-main", "folder" => sandbox.main },
        { "id" => "sp-remote", "folder" => folder, "machine" => "vps" },
      ] }.to_json })
      expect(sandbox.wt("new", "feat/x")).to be_success
      expect(sandbox.wt("rm", "feat/x", env: { "HC_TERMINAL_ID" => "t1" })).to be_success
      expect(sandbox.herdr_calls).to eq [["do", "space.close", "--id", "sp-task", "--confirmed", "true"]]
    end
  end

  requirement "wt は、herdr-app の一覧が null のとき、rm で、space を閉じられなかったと知らせ、ブランチまで消して成功で終わる" do
    it "一覧が null でも、知らせを出して worktree とブランチを消し、exit 0 で終わる" do
      sandbox.fake_command("herdr-app", replies: { "ls" => "null" })
      expect(sandbox.wt("new", "feat/x")).to be_success
      removed = sandbox.wt("rm", "feat/x", env: { "HC_TERMINAL_ID" => "t1" })
      expect(removed).to be_success, removed.output
      expect(removed.output).to include "could not list herdr spaces"
      expect(Dir.exist?(sandbox.path("worktrees/repo/feat-x"))).to be false
      expect(sandbox.git(sandbox.main, "branch", "--list", "feat/x")).to be_empty
      expect(sandbox.herdr_calls).to eq []
    end
  end

  requirement "wt は、herdr の外では space を開かず閉じない" do
    it "HC_TERMINAL_ID が無い時と PATH に herdr-app が無い時は、new も rm も herdr-app を呼ばない" do
      sandbox.fake_command("herdr-app", replies: { "ls" => { "spaces" => [] }.to_json })
      expect(sandbox.wt("new", "feat/x")).to be_success
      expect(sandbox.wt("rm", "feat/x")).to be_success
      expect(sandbox.herdr_calls).to eq []
      minimal = { "HC_TERMINAL_ID" => "t1", "PATH" => "/usr/bin:/bin" }
      expect(sandbox.run([sandbox.path("bin/wt"), "new", "feat/y"], env: minimal, chdir: sandbox.main)).to be_success
      expect(sandbox.run([sandbox.path("bin/wt"), "rm", "feat/y"], env: minimal, chdir: sandbox.main)).to be_success
      expect(sandbox.herdr_calls).to eq []
    end
  end

  requirement "zsh の wt 関数から rm すると、wt は、いた worktree が消えたら main に移る" do
    it "別の worktree を消した時はその場に残り、今いる worktree を消すと main に移る" do
      expect(sandbox.wt("new", "feat/x")).to be_success
      expect(sandbox.wt("new", "feat/y")).to be_success
      second = sandbox.path("worktrees/repo/feat-y")
      other_removed = sandbox.zsh("cd #{second} && wt rm -f feat/x 2>/dev/null; echo $?; pwd")
      expect(other_removed.stdout.lines(chomp: true)).to eq ["0", second]
      removed = sandbox.zsh("cd #{second} && wt rm -f feat/y 2>/dev/null; echo $?; pwd")
      expect(removed.stdout.lines(chomp: true)).to eq ["0", sandbox.main]
    end
  end

  requirement "wt は、`_` で始まる関数の無い AI のシェルでも、rm で worktree を消し、cd で worktree に移る" do
    it "`_` で始まる関数を消した zsh で、cd はブランチの worktree に移り、rm は消して main に戻る" do
      expect(sandbox.wt("new", "feat/x")).to be_success
      without_underscore = "unfunction -m '_*'; "
      moved = sandbox.zsh("#{without_underscore}wt cd feat/x; echo $?; pwd")
      expect(moved.stdout.lines(chomp: true)).to eq(["0", sandbox.path("worktrees/repo/feat-x")]), moved.output
      sandbox.fake_command("fzf", reads_input: true, picks: "repo/feat-x")
      picked = sandbox.zsh("#{without_underscore}wt cd; echo $?; pwd")
      expect(picked.stdout.lines(chomp: true)).to eq(["0", sandbox.path("worktrees/repo/feat-x")]), picked.output
      removed = sandbox.zsh("#{without_underscore}wt cd feat/x && wt rm -f feat/x 2>/dev/null; echo $?; pwd")
      expect(removed.stdout.lines(chomp: true)).to eq(["0", sandbox.main]), removed.output
    end
  end

  requirement "zsh の wt 関数から cd して worktree が決まらない場合、wt は、今いる場所に残って失敗で終わる" do
    it "無いブランチを渡した時と、fzf で選ばずに閉じた時は、0 でない exit で、場所が変わらない" do
      sandbox.fake_command("fzf", reads_input: true, exit_code: 130)
      unknown = sandbox.zsh("wt cd no/such 2>/dev/null; echo $?; pwd")
      expect(unknown.stdout.lines(chomp: true)).to match [/\A[1-9]\d*\z/, sandbox.main]
      cancelled = sandbox.zsh("wt cd; echo $?; pwd")
      expect(cancelled.stdout.lines(chomp: true)).to eq ["130", sandbox.main]
    end
  end

  requirement "端末で動かしているとき、wt は、wt_prepare の間、ログの最後の行を秒数と並べて画面に出す" do
    it "wt_prepare が出した行を、かかった秒数と並べて出し、JSON は標準出力に出す" do
      sandbox.recipe("wt_prepare() { echo downloading-gems; sleep 2; }\n")
      result = sandbox.wt_on_a_terminal("new", "feat/x")
      expect(result).to be_success, result.stderr
      expect(result.json["branch"]).to eq "feat/x"
      expect(result.stderr).to match(/\d+s downloading-gems/)
    end
  end

  requirement "wt は、wt_prepare が失敗したら、new で wt_start を呼ばず、worktree を残して止まる" do
    it "wt_prepare が boom を出して失敗すると、exit 1 で知らせ、wt_start は呼ばれず、フォルダが残る" do
      sandbox.recipe(<<~SH)
        wt_prepare() { echo boom >&2; return 1; }
        wt_start() { echo started >> "$(wt main)/ran.log"; }
      SH
      failed = sandbox.wt("new", "feat/x")
      expect(failed.exit_code).to eq 1
      expect(failed.stderr).to include "wt: setup failed; the worktree is kept (remove it with: wt rm -f feat/x)"
      expect(File.exist?(sandbox.path("worktrees/repo/feat-x"))).to be true
      expect(File.exist?(sandbox.path("repo/ran.log"))).to be false
    end
  end

  requirement "wt は、rm で wt_stop が失敗したら wt_cleanup を呼ばずに止まり、-f なら呼ぶ" do
    it "wt_stop が失敗すると exit 1 で wt_cleanup は呼ばれず、-f なら wt_cleanup が呼ばれてから消える" do
      sandbox.recipe(<<~SH)
        wt_stop() { return 1; }
        wt_cleanup() { echo cleaned >> "$(wt main)/ran.log"; }
      SH
      expect(sandbox.wt("new", "feat/x")).to be_success
      failed = sandbox.wt("rm", "feat/x")
      expect(failed.exit_code).to eq 1
      expect(File.exist?(sandbox.path("repo/ran.log"))).to be false
      expect(sandbox.wt("rm", "-f", "feat/x")).to be_success
      expect(sandbox.read("repo/ran.log")).to eq "cleaned\n"
    end
  end

  requirement "wt は、wt_start が失敗したら、理由とログの場所を出して止まる" do
    it "main で wt start すると、wt_start の失敗で exit 1 になり、ログの場所を知らせる" do
      sandbox.recipe("wt_start() { return 1; }\n")
      failed = sandbox.wt("start")
      expect(failed.exit_code).to eq 1
      expect(failed.stderr).to include "wt: wt_start failed. full log: #{sandbox.path('repo/.git/wt.log')}"
    end
  end
end
