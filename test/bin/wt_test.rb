require "minitest/autorun"
require_relative "../support/wt_sandbox"

describe "wt" do
  let(:sandbox) { WtSandbox.new }
  after { sandbox.cleanup }

  describe "new" do
    it "worktree を作り、ブランチとフォルダを JSON で返す" do
      result = sandbox.wt("new", "feat/x")
      assert result.success?, result.stderr
      assert_equal({ "branch" => "feat/x", "path" => sandbox.worktree_folder("feat-x"), "wt_log" => sandbox.log_of("feat-x") }, result.json)
      assert File.directory?(sandbox.worktree_folder("feat-x"))
    end

    it "wt_prepare の wt info で足した値を JSON に出す" do
      sandbox.recipe(%(wt_prepare() { echo installing; wt info url=http://localhost:3000; wt info "note=a b=c"; }\n))
      created = sandbox.wt("new", "feat/x").json
      assert_equal "http://localhost:3000", created["url"]
      assert_equal "a b=c", created["note"]
      assert_equal [created], sandbox.wt("ls").json.drop(1).map { it.except("state", "down") }
    end

    it "PATH に wt の置き場が無くても、.wt.sh から wt と hc-bg を呼べる" do
      sandbox.recipe(%(wt_prepare() { wt info "found=$(command -v wt) $(command -v hc-bg)"; }\n))
      found = sandbox.wt_with_path("/usr/bin:/bin", "new", "feat/x").json["found"]
      assert_equal "#{WtSandbox::TOOLS}/wt #{WtSandbox::TOOLS}/hc-bg", found
    end

    it "段階を stderr に出し、stdout は JSON だけにする" do
      sandbox.recipe("wt_prepare() { echo installing; }\n")
      result = sandbox.wt("new", "feat/x")
      result.json
      assert_includes result.stderr, "wt: creating worktree: "
      assert_includes result.stderr, "wt: running wt_prepare (log: "
      refute_includes result.stderr, "installing"
    end

    it "端末なら、wt_prepare の間ログの最後の行を出す" do
      sandbox.recipe("wt_prepare() { echo downloading-gems; sleep 2; }\n")
      result = sandbox.wt_on_a_terminal("new", "feat/x")
      assert result.success?, result.stderr
      assert_equal "feat/x", result.json["branch"]
      assert_match(/\d+s downloading-gems/, result.stderr)
    end

    it "wt_prepare が失敗したら止まり、worktree は残す" do
      sandbox.recipe("wt_prepare() { echo boom >&2; return 1; }\n")
      result = sandbox.wt("new", "feat/x")
      assert_equal 1, result.exit_code
      assert_includes result.stderr, "boom"
      assert_includes result.stderr, "setup failed"
      assert File.directory?(sandbox.worktree_folder("feat-x"))
    end

    it "ブランチに worktree がもうあれば止まる" do
      sandbox.wt("new", "feat/x")
      result = sandbox.wt("new", "feat/x")
      assert_equal 1, result.exit_code
      assert_includes result.stderr, "already has a worktree"
    end

    it "2つのブランチが同じフォルダ名になるなら止まり、ブランチも作らない" do
      sandbox.wt("new", "feat/x")
      result = sandbox.wt("new", "feat-x")
      assert_equal 1, result.exit_code
      assert_includes result.stderr, "already exists"
      assert_equal "", sandbox.repo_git("branch", "--list", "feat-x")
    end
  end

  describe "rm" do
    it "worktree と、失う物の無いブランチを消す" do
      sandbox.wt("new", "feat/x")
      result = sandbox.wt("rm", "feat/x")
      assert result.success?, result.stderr
      refute File.exist?(sandbox.worktree_folder("feat-x"))
      assert_equal "", sandbox.repo_git("branch", "--list", "feat/x")
    end

    it "ほかに無いコミットを持つブランチは残す" do
      sandbox.wt("new", "feat/x")
      sandbox.repo_git("commit", "-q", "--allow-empty", "-m", "only here", cwd: sandbox.worktree_folder("feat-x"))
      result = sandbox.wt("rm", "feat/x")
      assert result.success?, result.stderr
      assert_includes result.stderr, "kept branch feat/x"
      assert_includes sandbox.repo_git("branch", "--list", "feat/x"), "feat/x"
    end

    it "消す前に、worktree の中で wt_stop を動かす" do
      marker = File.join(sandbox.root, "torn-down")
      sandbox.recipe(%(wt_stop() { git branch --show-current > "#{marker}"; }\n))
      sandbox.wt("new", "feat/x")
      assert sandbox.wt("rm", "feat/x").success?
      assert_equal "feat/x\n", File.read(marker)
    end

    it "段階を stderr に出す" do
      sandbox.recipe("wt_stop() { :; }\n")
      sandbox.wt("new", "feat/x")
      result = sandbox.wt("rm", "feat/x")
      assert_includes result.stderr, "wt: running wt_stop (log: "
      assert_includes result.stderr, "wt: removing worktree: "
    end

    it "未コミットの変更があれば止まり、-f なら消す" do
      sandbox.wt("new", "feat/x")
      sandbox.touch(File.join(sandbox.worktree_folder("feat-x"), "dirty.txt"))
      result = sandbox.wt("rm", "feat/x")
      assert_equal 1, result.exit_code
      assert_includes result.stderr, "uncommitted changes"
      assert sandbox.wt("rm", "-f", "feat/x").success?
      refute File.exist?(sandbox.worktree_folder("feat-x"))
    end

    it "wt_stop が失敗したら止まり、-f なら消す" do
      sandbox.recipe("wt_stop() { return 1; }\n")
      sandbox.wt("new", "feat/x")
      result = sandbox.wt("rm", "feat/x")
      assert_equal 1, result.exit_code
      assert_includes result.stderr, "wt_stop failed"
      assert sandbox.wt("rm", "-f", "feat/x").success?
    end
  end

  describe "役目ごとの関数" do
    def logging(functions)
      log = File.join(sandbox.root, "ran")
      sandbox.recipe(functions.map { %(#{it}() { echo "#{it} $(wt name)" >> "#{log}"; }\n) }.join)
      -> { File.readlines(log, chomp: true).tap { File.delete(log) } }
    end

    let(:all) { %w[wt_prepare wt_start wt_stop wt_cleanup] }

    it "new は prepare と start、rm は stop と cleanup をこの順に呼ぶ" do
      ran = logging(all)
      assert sandbox.wt("new", "feat/x").success?
      assert_equal ["wt_prepare feat-x", "wt_start feat-x"], ran.call
      assert sandbox.wt("rm", "feat/x").success?
      assert_equal ["wt_stop feat-x", "wt_cleanup feat-x"], ran.call
    end

    it "start と stop は、その関数だけを main でも worktree でも呼ぶ" do
      ran = logging(all)
      sandbox.wt("new", "feat/x")
      ran.call
      assert_equal "main", sandbox.wt("start").json["branch"]
      assert sandbox.wt("stop", "main", cwd: sandbox.worktree_folder("feat-x")).success?
      assert sandbox.wt("start", "feat/x").success?
      assert sandbox.wt("stop", cwd: sandbox.worktree_folder("feat-x")).success?
      assert_equal ["wt_start main", "wt_stop main", "wt_start feat-x", "wt_stop feat-x"], ran.call
    end

    it "main の wt info は wt start の JSON に出る" do
      sandbox.recipe("wt_start() { wt info url=http://api.localhost; }\n")
      assert_equal "http://api.localhost", sandbox.wt("start").json["url"]
      assert_equal "http://api.localhost", sandbox.wt("ls").json.first["url"]
    end

    it "start が失敗したらそう言う" do
      sandbox.recipe("wt_start() { return 1; }\n")
      result = sandbox.wt("start")
      assert_equal 1, result.exit_code
      assert_includes result.stderr, "wt_start failed"
    end

    it "prepare が失敗したら start を呼ばない" do
      marker = File.join(sandbox.root, "started")
      sandbox.recipe(%(wt_prepare() { return 1; }\nwt_start() { touch "#{marker}"; }\n))
      assert_equal 1, sandbox.wt("new", "feat/x").exit_code
      refute File.exist?(marker)
    end

    it "stop が失敗したら cleanup を呼ばず、-f なら呼ぶ" do
      marker = File.join(sandbox.root, "cleaned")
      sandbox.recipe(%(wt_stop() { return 1; }\nwt_cleanup() { touch "#{marker}"; }\n))
      sandbox.wt("new", "feat/x")
      assert_equal 1, sandbox.wt("rm", "feat/x").exit_code
      refute File.exist?(marker)
      assert sandbox.wt("rm", "-f", "feat/x").success?
      assert File.exist?(marker)
    end

    it "start と stop は知らないブランチで止まる" do
      %w[start stop].each do |command|
        result = sandbox.wt(command, "nope")
        assert_equal 1, result.exit_code, command
        assert_includes result.stderr, "no worktree for branch", command
      end
    end
  end

  describe "ls と path" do
    it "ls は worktree を並べ、path はそのフォルダを返す" do
      sandbox.wt("new", "feat/x")
      assert_equal ["main", "feat/x"], sandbox.wt("ls").json.map { it["branch"] }
      assert_equal "#{sandbox.worktree_folder('feat-x')}\n", sandbox.wt("path", "feat/x").stdout
    end

    it "ls は main を先頭に置き、main の印と wt.log の場所を出す" do
      main = { "branch" => "main", "path" => sandbox.main, "main" => true, "wt_log" => File.join(sandbox.main, ".git/wt.log") }
      assert_equal [main], sandbox.wt("ls").json

      sandbox.wt("new", "feat/x")
      listed = sandbox.wt("ls", cwd: sandbox.worktree_folder("feat-x")).json

      assert_equal main, listed.first
      assert_equal [nil, sandbox.log_of("feat-x")], [listed.last["main"], listed.last["wt_log"]]
    end

    def listening_server = TCPServer.new("127.0.0.1", 0)

    def state_of_main(info)
      sandbox.recipe("wt_start() { wt info #{info}; }\n")
      sandbox.wt("start")
      sandbox.wt("ls").json.first.slice("state", "down")
    end

    it "ls は info のポートが全部待ち受けていれば running" do
      server = listening_server
      port = server.addr[1]

      assert_equal({ "state" => "running" }, state_of_main("local=http://localhost:#{port}"))
    ensure
      server&.close
    end

    it "ls は info のポートがどれも待ち受けていなければ stopped" do
      server = listening_server
      port = server.addr[1]
      server.close

      assert_equal({ "state" => "stopped" }, state_of_main("local=http://localhost:#{port}"))
    end

    it "ls は一部だけ待ち受けていれば partial で、待ち受けていない物を down に並べる" do
      up, closed = listening_server, listening_server
      up_port, closed_port = up.addr[1], closed.addr[1]
      closed.close

      state = state_of_main("local=http://localhost:#{up_port} redis=localhost:#{closed_port}")

      assert_equal({ "state" => "partial", "down" => ["redis=localhost:#{closed_port}"] }, state)
    ensure
      up&.close
    end

    it "ls はポートが1つも無い行には state を出さない" do
      assert_equal({}, state_of_main("url=http://api.localhost"))
    end

    it "rm は main のブランチを断り、main を残す" do
      result = sandbox.wt("rm", "-f", "main")

      assert_equal 1, result.exit_code
      assert_includes result.stderr, "no worktree for branch main"
      assert File.directory?(File.join(sandbox.main, ".git"))
    end

    it "worktree の中からも使える" do
      sandbox.wt("new", "feat/x")
      result = sandbox.wt("ls", cwd: sandbox.worktree_folder("feat-x"))
      assert result.success?, result.stderr
      assert_equal ["main", "feat/x"], result.json.map { it["branch"] }
    end

    it "path は main で開いているブランチなら main のフォルダを返す" do
      assert_equal "#{sandbox.main}\n", sandbox.wt("path", "main").stdout
    end

    it "rm と path は知らないブランチで止まる" do
      [["rm", "nope"], ["path", "nope"]].each do |args|
        result = sandbox.wt(*args)
        assert_equal 1, result.exit_code, args
        assert_includes result.stderr, "no worktree for branch", args
      end
    end
  end

  describe ".wt.sh から呼ぶ物" do
    it "main はどこからでも main のフォルダを返す" do
      sandbox.wt("new", "feat/x")
      [sandbox.main, sandbox.worktree_folder("feat-x")].each do |cwd|
        assert_equal "#{sandbox.main}\n", sandbox.wt("main", cwd:).stdout
      end
    end

    it "copy-from-main はファイルもフォルダも同じ場所へ写し、無い物はログに1行出して飛ばす" do
      %w[.env apps/web/.env.local vendor/lib/a .claude/local].each { sandbox.touch(File.join(sandbox.main, it)) }
      sandbox.recipe("wt_prepare() { wt copy-from-main .env apps/web/.env.local vendor .claude no-such-file; }\n")
      result = sandbox.wt("new", "feat/x")
      assert result.success?, result.stderr
      %w[.env apps/web/.env.local vendor/lib/a .claude/local].each do |name|
        assert File.file?(File.join(sandbox.worktree_folder("feat-x"), name)), name
      end
      assert_includes File.read(sandbox.log_of("feat-x")), "wt: skipped no-such-file: not in the main checkout"
    end

    it "copy-from-main は追跡中のファイルがあるフォルダにも入れ子を作らない" do
      sandbox.touch(File.join(sandbox.main, ".claude/tracked"))
      sandbox.repo_git("add", ".claude/tracked")
      sandbox.repo_git("commit", "-q", "-m", "tracked")
      sandbox.touch(File.join(sandbox.main, ".claude/local"))
      sandbox.recipe("wt_prepare() { wt copy-from-main .claude; }\n")
      sandbox.wt("new", "feat/x")
      assert File.file?(File.join(sandbox.worktree_folder("feat-x"), ".claude/local"))
      refute File.exist?(File.join(sandbox.worktree_folder("feat-x"), ".claude/.claude"))
    end

    it "name は今の worktree の名前を URL に使える形で返す" do
      sandbox.wt("new", "feat/Foo_bar")
      subfolder = File.join(sandbox.worktree_folder("feat-Foo_bar"), "sub")
      FileUtils.mkdir_p(subfolder)
      assert_equal "feat-foo-bar\n", sandbox.wt("name", cwd: subfolder).stdout
    end

    it "name は24文字までに切る" do
      sandbox.wt("new", "feat/a-very-long-branch-name-for-names")
      result = sandbox.wt("name", cwd: sandbox.worktree_folder("feat-a-very-long-branch-name-for-names"))
      assert_equal "feat-a-very-long-branch-\n", result.stdout
    end

    it "name は main では main を返し、copy-from-main は main では止まる" do
      assert_equal "main\n", sandbox.wt("name").stdout
      [["copy-from-main", ".env"]].each do |args|
        result = sandbox.wt(*args)
        assert_equal 1, result.exit_code, args
        assert_includes result.stderr, "inside a worktree other than the main checkout", args
      end
    end

    it "free-port は、ほかの worktree の wt info にある localhost のポートを飛ばす" do
      sandbox.recipe(%(wt_prepare() { wt info local=http://localhost:42100 db=localhost:42101; }\n))
      sandbox.wt("new", "feat/x")
      assert_equal "42102\n", sandbox.wt("free-port", "42100").stdout
    end

    it "free-port は、main の wt info のポートも飛ばし、自分の wt info のポートは飛ばさない" do
      sandbox.recipe("wt_start() { wt info local=http://localhost:42200; }\n")
      sandbox.wt("start")
      sandbox.recipe("")
      sandbox.wt("new", "feat/x")

      assert_equal "42200\n", sandbox.wt("free-port", "42200").stdout
      assert_equal "42201\n", sandbox.wt("free-port", "42200", cwd: sandbox.worktree_folder("feat-x")).stdout
    end

    it "free-port は、何かが待ち受けているポートを飛ばす" do
      server = TCPServer.new("127.0.0.1", 0)
      port = server.addr[1]
      assert_equal "#{port + 1}\n", sandbox.wt("free-port", port.to_s).stdout
    ensure
      server&.close
    end
  end

  describe "失敗" do
    it "git のリポジトリの外では止まる" do
      outside = File.join(sandbox.root, "plain")
      FileUtils.mkdir_p(outside)
      result = sandbox.wt("ls", cwd: outside)
      assert_equal 1, result.exit_code
      assert_includes result.stderr, "run this inside a git repository"
    end

    it "引数が違えば使い方を出して止まる" do
      [%w[new], %w[new -b], %w[new a b], %w[rm], %w[path], %w[copy-from-main], %w[free-port], %w[free-port x], %w[info], %w[info url], %w[info =x], %w[nonsense], %w[ls extra], %w[start a b], %w[stop a b], %w[rm --help], %w[ls --version], %w[new -v x]].each do |args|
        result = sandbox.wt(*args)
        assert_equal 1, result.exit_code, args
        assert_match(/\Awt: usage: wt .*\n\z/, result.stderr, args)
      end
    end

    it "--help は使い方を stdout に出す" do
      result = sandbox.wt("--help")
      assert result.success?
      assert_includes result.stdout, "wt new <branch>"
    end
  end
end

describe "wt（シェルの関数なし。Claude Code のシェルと同じ）" do
  let(:sandbox) { WtSandbox.new }
  after { sandbox.cleanup }

  it "herdr の中の new は、フォーカスを動かさずに space を開き、JSON だけを出す" do
    sandbox.herdr_has_spaces
    result = sandbox.wt_in_herdr("new", "feat/x")
    assert_equal "feat/x", result.json["branch"]
    assert_equal ["do space.new --name feat/x --folder #{sandbox.worktree_folder('feat-x')} --focus false"], sandbox.herdr_actions
  end

  it "herdr の中の rm は、その worktree の space だけを閉じる" do
    sandbox.herdr_has_spaces
    sandbox.wt("new", "feat/x")
    assert sandbox.wt_in_herdr("rm", "feat/x").success?
    assert_equal ["do space.close --id sp-task --confirmed true"], sandbox.herdr_actions
  end

  it "失敗した rm は space を残す" do
    sandbox.herdr_has_spaces
    sandbox.wt("new", "feat/x")
    sandbox.touch(File.join(sandbox.worktree_folder("feat-x"), "dirty.txt"))
    refute sandbox.wt_in_herdr("rm", "feat/x").success?
    assert_empty sandbox.herdr_actions
  end

  it "herdr の外では space に触らない" do
    sandbox.herdr_has_spaces
    sandbox.wt("new", "feat/x")
    sandbox.wt("rm", "feat/x")
    assert_empty sandbox.herdr_actions
  end

  it "herdr-app が無ければ、HC_TERMINAL_ID があっても触らず new は成功する" do
    result = sandbox.wt_with_path("/usr/bin:/bin", "new", "feat/x", env: { "HC_TERMINAL_ID" => "t1" })
    assert result.success?, result.output
    assert_empty sandbox.calls("herdr-app")
  end
end

describe "wt（zsh の関数）" do
  let(:sandbox) { WtSandbox.new }
  after { sandbox.cleanup }

  def rm_from(start, *args)
    result = sandbox.zsh(%(wt rm #{args.join(' ')} > /dev/null 2>&1; echo $?; pwd), cwd: start)
    result.stdout.lines.map(&:chomp)
  end

  it "herdr の中の new は、フォーカスを動かさずに space を開き、JSON も出す" do
    sandbox.herdr_has_spaces
    result = sandbox.zsh("wt new feat/x", in_herdr: true)
    assert_equal "feat/x", result.json["branch"]
    assert_equal ["do space.new --name feat/x --folder #{sandbox.worktree_folder('feat-x')} --focus false"], sandbox.herdr_actions
  end

  it "herdr の中の rm は、その worktree の space だけを閉じる" do
    sandbox.herdr_has_spaces
    sandbox.wt("new", "feat/x")
    sandbox.zsh("wt rm feat/x", in_herdr: true)
    assert_equal ["do space.close --id sp-task --confirmed true"], sandbox.herdr_actions
  end

  it "失敗した rm は space を残す" do
    sandbox.herdr_has_spaces
    sandbox.wt("new", "feat/x")
    sandbox.touch(File.join(sandbox.worktree_folder("feat-x"), "dirty.txt"))
    sandbox.zsh("wt rm feat/x", in_herdr: true)
    assert_empty sandbox.herdr_actions
  end

  it "herdr の外では space に触らない" do
    sandbox.herdr_has_spaces
    sandbox.zsh("wt new feat/x && wt rm feat/x")
    assert_empty sandbox.herdr_actions
  end

  it "worktree の中から rm すると、main のフォルダに移る" do
    sandbox.wt("new", "feat/x")
    subfolder = File.join(sandbox.worktree_folder("feat-x"), "sub")
    FileUtils.mkdir_p(subfolder)
    assert_equal ["0", sandbox.main], rm_from(subfolder, "-f", "feat/x")
    refute File.exist?(sandbox.worktree_folder("feat-x"))
  end

  it "失敗した rm は、元のフォルダに残る" do
    sandbox.wt("new", "feat/x")
    sandbox.touch(File.join(sandbox.worktree_folder("feat-x"), "dirty.txt"))
    assert_equal ["1", sandbox.worktree_folder("feat-x")], rm_from(sandbox.worktree_folder("feat-x"), "feat/x")
  end

  it "ほかの worktree から rm しても移らない" do
    sandbox.wt("new", "feat/x")
    sandbox.wt("new", "feat/x-2")
    assert_equal ["0", sandbox.worktree_folder("feat-x-2")], rm_from(sandbox.worktree_folder("feat-x-2"), "feat/x")
    refute File.exist?(sandbox.worktree_folder("feat-x"))
  end
end
