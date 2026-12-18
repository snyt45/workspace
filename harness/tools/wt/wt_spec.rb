require_relative "../../spec_helper"
require_relative "../../../test/support/wt_sandbox"

RSpec.part do
  let(:sandbox) { WtSandbox.new }
  after { sandbox.cleanup }

  def logging(functions)
    log = File.join(sandbox.root, "ran")
    sandbox.recipe(functions.map { |name| %(#{name}() { echo "#{name} $(wt name)" >> "#{log}"; }\n) }.join)
    -> { File.readlines(log, chomp: true).tap { File.delete(log) } }
  end

  def state_of_main(info)
    sandbox.recipe("wt_start() { wt info #{info}; }\n")
    sandbox.wt("start")
    sandbox.wt("ls").json.first.slice("state", "down")
  end

  def listening_server = TCPServer.new("127.0.0.1", 0)

  def rm_from(start, *args)
    result = sandbox.zsh(%(wt rm #{args.join(' ')} > /dev/null 2>&1; echo $?; pwd), cwd: start)
    result.stdout.lines.map(&:chomp)
  end

  def expect_stops(result, says, label = nil)
    expect(result.exit_code).to eq(1), label.to_s
    expect(result.stderr).to include(says), label.to_s
  end

  requirement "並べる作業どうしで、フォルダ・名前・ポートがぶつからない" do
    it "new は worktree を作り、ブランチとフォルダを JSON で返す" do
      result = sandbox.wt("new", "feat/x")
      expect(result).to be_success, result.stderr
      expect(result.json).to eq("branch" => "feat/x", "path" => sandbox.worktree_folder("feat-x"), "wt_log" => sandbox.log_of("feat-x"))
      expect(File.directory?(sandbox.worktree_folder("feat-x"))).to be true
    end

    it "wt_prepare の wt info で足した値を JSON に出し、ls にも出す" do
      sandbox.recipe(%(wt_prepare() { echo installing; wt info url=http://localhost:3000; wt info "note=a b=c"; }\n))
      created = sandbox.wt("new", "feat/x").json
      expect(created["url"]).to eq "http://localhost:3000"
      expect(created["note"]).to eq "a b=c"
      expect(sandbox.wt("ls").json.drop(1).map { |row| row.except("state", "down") }).to eq [created]
    end

    it "main の wt info は wt start の JSON と ls に出る" do
      sandbox.recipe("wt_start() { wt info url=http://api.localhost; }\n")
      expect(sandbox.wt("start").json["url"]).to eq "http://api.localhost"
      expect(sandbox.wt("ls").json.first["url"]).to eq "http://api.localhost"
    end

    it "name は今の worktree の名前を URL に使える形で返す" do
      sandbox.wt("new", "feat/Foo_bar")
      subfolder = File.join(sandbox.worktree_folder("feat-Foo_bar"), "sub")
      FileUtils.mkdir_p(subfolder)
      expect(sandbox.wt("name", cwd: subfolder).stdout).to eq "feat-foo-bar\n"
    end

    it "name は24文字までに切る" do
      sandbox.wt("new", "feat/a-very-long-branch-name-for-names")
      result = sandbox.wt("name", cwd: sandbox.worktree_folder("feat-a-very-long-branch-name-for-names"))
      expect(result.stdout).to eq "feat-a-very-long-branch-\n"
    end

    it "name は main では main を返し、copy-from-main は main では止まる" do
      expect(sandbox.wt("name").stdout).to eq "main\n"
      expect_stops sandbox.wt("copy-from-main", ".env"), "inside a worktree other than the main checkout"
    end

    it "free-port は、ほかの worktree の wt info にある localhost のポートを飛ばす" do
      sandbox.recipe(%(wt_prepare() { wt info local=http://localhost:42100 db=localhost:42101; }\n))
      sandbox.wt("new", "feat/x")
      expect(sandbox.wt("free-port", "42100").stdout).to eq "42102\n"
    end

    it "free-port は、main の wt info のポートも飛ばし、自分の wt info のポートは飛ばさない" do
      sandbox.recipe("wt_start() { wt info local=http://localhost:42200; }\n")
      sandbox.wt("start")
      sandbox.recipe("")
      sandbox.wt("new", "feat/x")

      expect(sandbox.wt("free-port", "42200").stdout).to eq "42200\n"
      expect(sandbox.wt("free-port", "42200", cwd: sandbox.worktree_folder("feat-x")).stdout).to eq "42201\n"
    end

    it "free-port は、何かが待ち受けているポートを飛ばす" do
      server = TCPServer.new("127.0.0.1", 0)
      port = server.addr[1]
      expect(sandbox.wt("free-port", port.to_s).stdout).to eq "#{port + 1}\n"
    ensure
      server&.close
    end
  end

  requirement ".wt.sh の関数は、決まった時にだけ、決まった順で呼ぶ" do
    let(:all) { %w[wt_prepare wt_start wt_stop wt_cleanup] }

    it "new は prepare と start、rm は stop と cleanup をこの順に呼ぶ" do
      ran = logging(all)
      expect(sandbox.wt("new", "feat/x")).to be_success
      expect(ran.call).to eq ["wt_prepare feat-x", "wt_start feat-x"]
      expect(sandbox.wt("rm", "feat/x")).to be_success
      expect(ran.call).to eq ["wt_stop feat-x", "wt_cleanup feat-x"]
    end

    it "start と stop は、その関数だけを main でも worktree でも呼ぶ" do
      ran = logging(all)
      sandbox.wt("new", "feat/x")
      ran.call
      expect(sandbox.wt("start").json["branch"]).to eq "main"
      expect(sandbox.wt("stop", "main", cwd: sandbox.worktree_folder("feat-x"))).to be_success
      expect(sandbox.wt("start", "feat/x")).to be_success
      expect(sandbox.wt("stop", cwd: sandbox.worktree_folder("feat-x"))).to be_success
      expect(ran.call).to eq ["wt_start main", "wt_stop main", "wt_start feat-x", "wt_stop feat-x"]
    end

    it "prepare が失敗したら start を呼ばない" do
      marker = File.join(sandbox.root, "started")
      sandbox.recipe(%(wt_prepare() { return 1; }\nwt_start() { touch "#{marker}"; }\n))
      expect(sandbox.wt("new", "feat/x").exit_code).to eq 1
      expect(File.exist?(marker)).to be false
    end

    it "stop が失敗したら cleanup を呼ばず、-f なら呼ぶ" do
      marker = File.join(sandbox.root, "cleaned")
      sandbox.recipe(%(wt_stop() { return 1; }\nwt_cleanup() { touch "#{marker}"; }\n))
      sandbox.wt("new", "feat/x")
      expect(sandbox.wt("rm", "feat/x").exit_code).to eq 1
      expect(File.exist?(marker)).to be false
      expect(sandbox.wt("rm", "-f", "feat/x")).to be_success
      expect(File.exist?(marker)).to be true
    end

    it "消す前に、worktree の中で wt_stop を動かす" do
      marker = File.join(sandbox.root, "torn-down")
      sandbox.recipe(%(wt_stop() { git branch --show-current > "#{marker}"; }\n))
      sandbox.wt("new", "feat/x")
      expect(sandbox.wt("rm", "feat/x")).to be_success
      expect(File.read(marker)).to eq "feat/x\n"
    end

  end

  requirement ".wt.sh の中から、main の物と、wt の横の道具（hc-bg）を使える" do
    it "main はどこからでも main のフォルダを返す" do
      sandbox.wt("new", "feat/x")
      [sandbox.main, sandbox.worktree_folder("feat-x")].each do |cwd|
        expect(sandbox.wt("main", cwd:).stdout).to eq "#{sandbox.main}\n"
      end
    end

    it "copy-from-main はファイルもフォルダも同じ場所へ写し、無い物はログに1行出して飛ばす" do
      %w[.env apps/web/.env.local vendor/lib/a .claude/local].each { |name| sandbox.touch(File.join(sandbox.main, name)) }
      sandbox.recipe("wt_prepare() { wt copy-from-main .env apps/web/.env.local vendor .claude no-such-file; }\n")
      result = sandbox.wt("new", "feat/x")
      expect(result).to be_success, result.stderr
      %w[.env apps/web/.env.local vendor/lib/a .claude/local].each do |name|
        expect(File.file?(File.join(sandbox.worktree_folder("feat-x"), name))).to be(true), name
      end
      expect(File.read(sandbox.log_of("feat-x"))).to include "wt: skipped no-such-file: not in the main checkout"
    end

    it "copy-from-main は追跡中のファイルがあるフォルダにも入れ子を作らない" do
      sandbox.touch(File.join(sandbox.main, ".claude/tracked"))
      sandbox.repo_git("add", ".claude/tracked")
      sandbox.repo_git("commit", "-q", "-m", "tracked")
      sandbox.touch(File.join(sandbox.main, ".claude/local"))
      sandbox.recipe("wt_prepare() { wt copy-from-main .claude; }\n")
      sandbox.wt("new", "feat/x")
      expect(File.file?(File.join(sandbox.worktree_folder("feat-x"), ".claude/local"))).to be true
      expect(File.exist?(File.join(sandbox.worktree_folder("feat-x"), ".claude/.claude"))).to be false
    end

    it "PATH に wt の置き場が無くても、.wt.sh から wt と hc-bg を呼べる（リンク越しでも）" do
      sandbox.recipe(%(wt_prepare() { wt info "found=$(command -v wt) $(command -v hc-bg)"; }\n))
      found = sandbox.wt_with_path("/usr/bin:/bin", "new", "feat/x").json["found"]
      expect(found).to eq "#{WtSandbox::TOOLS}/wt #{WtSandbox::TOOLS}/hc-bg"
    end
  end

  requirement "wt new は、origin の既定ブランチと手元の同じ名前のブランチのうち、進んでいるほうから始める" do
    before { sandbox.add_origin }

    it "手元に push していないコミットがあれば、手元から始める" do
      sandbox.commit_on_main("local only")
      sandbox.wt("new", "feat/x")
      expect(sandbox.subject_of("feat-x")).to eq "local only"
    end

    it "origin のほうが進んでいれば、origin から始める" do
      sandbox.commit_on_main("on origin")
      sandbox.push_main
      sandbox.drop_last_commit_of_main
      result = sandbox.wt("new", "feat/x")
      expect(sandbox.subject_of("feat-x")).to eq "on origin"
      expect(result.stderr).not_to include "each have commits"
    end

    it "どちらも相手に無いコミットを持つときは、origin から始め、そのことを1行知らせる" do
      sandbox.commit_on_main("on origin")
      sandbox.push_main
      sandbox.drop_last_commit_of_main
      sandbox.commit_on_main("local only")
      result = sandbox.wt("new", "feat/x")
      expect(sandbox.subject_of("feat-x")).to eq "on origin"
      expect(result.stderr.lines.grep(/each have commits/).size).to eq 1
    end

    it "手元の同じ名前のブランチが無ければ、origin から始める" do
      sandbox.repo_git("checkout", "-q", "-b", "other")
      sandbox.repo_git("branch", "-q", "-D", "main")
      sandbox.wt("new", "feat/x")
      expect(sandbox.subject_of("feat-x")).to eq "first"
    end
  end

  requirement "ls と path は、今の worktree とサーバーの状態をそのまま見せる" do
    it "ls は worktree を並べ、path はそのフォルダを返す" do
      sandbox.wt("new", "feat/x")
      expect(sandbox.wt("ls").json.map { |row| row["branch"] }).to eq ["main", "feat/x"]
      expect(sandbox.wt("path", "feat/x").stdout).to eq "#{sandbox.worktree_folder('feat-x')}\n"
    end

    it "ls は main を先頭に置き、main の印と wt.log の場所を出す" do
      main = { "branch" => "main", "path" => sandbox.main, "main" => true, "wt_log" => File.join(sandbox.main, ".git/wt.log") }
      expect(sandbox.wt("ls").json).to eq [main]

      sandbox.wt("new", "feat/x")
      listed = sandbox.wt("ls", cwd: sandbox.worktree_folder("feat-x")).json

      expect(listed.first).to eq main
      expect([listed.last["main"], listed.last["wt_log"]]).to eq [nil, sandbox.log_of("feat-x")]
    end

    it "ls は info のポートが全部待ち受けていれば running" do
      server = listening_server
      expect(state_of_main("local=http://localhost:#{server.addr[1]}")).to eq("state" => "running")
    ensure
      server&.close
    end

    it "ls は info のポートがどれも待ち受けていなければ stopped" do
      server = listening_server
      port = server.addr[1]
      server.close
      expect(state_of_main("local=http://localhost:#{port}")).to eq("state" => "stopped")
    end

    it "ls は一部だけ待ち受けていれば partial で、待ち受けていない物を down に並べる" do
      up, closed = listening_server, listening_server
      up_port, closed_port = up.addr[1], closed.addr[1]
      closed.close

      state = state_of_main("local=http://localhost:#{up_port} redis=localhost:#{closed_port}")

      expect(state).to eq("state" => "partial", "down" => ["redis=localhost:#{closed_port}"])
    ensure
      up&.close
    end

    it "ls はポートが1つも無い行には state を出さない" do
      expect(state_of_main("url=http://api.localhost")).to eq({})
    end

    it "worktree の中からも使える" do
      sandbox.wt("new", "feat/x")
      result = sandbox.wt("ls", cwd: sandbox.worktree_folder("feat-x"))
      expect(result).to be_success, result.stderr
      expect(result.json.map { |row| row["branch"] }).to eq ["main", "feat/x"]
    end

    it "path は main で開いているブランチなら main のフォルダを返す" do
      expect(sandbox.wt("path", "main").stdout).to eq "#{sandbox.main}\n"
    end
  end

  requirement "消すときは、作った物を残さず、未コミットの変更は消さない" do
    it "worktree と、失う物の無いブランチを消す" do
      sandbox.wt("new", "feat/x")
      result = sandbox.wt("rm", "feat/x")
      expect(result).to be_success, result.stderr
      expect(File.exist?(sandbox.worktree_folder("feat-x"))).to be false
      expect(sandbox.repo_git("branch", "--list", "feat/x")).to eq ""
    end

    it "ほかに無いコミットを持つブランチは残す" do
      sandbox.wt("new", "feat/x")
      sandbox.repo_git("commit", "-q", "--allow-empty", "-m", "only here", cwd: sandbox.worktree_folder("feat-x"))
      result = sandbox.wt("rm", "feat/x")
      expect(result).to be_success, result.stderr
      expect(result.stderr).to include "kept branch feat/x"
      expect(sandbox.repo_git("branch", "--list", "feat/x")).to include "feat/x"
    end

    it "未コミットの変更があれば止まり、-f なら消す" do
      sandbox.wt("new", "feat/x")
      sandbox.touch(File.join(sandbox.worktree_folder("feat-x"), "dirty.txt"))
      expect_stops sandbox.wt("rm", "feat/x"), "uncommitted changes"
      expect(sandbox.wt("rm", "-f", "feat/x")).to be_success
      expect(File.exist?(sandbox.worktree_folder("feat-x"))).to be false
    end

    it "wt_stop が失敗したら止まり、-f なら消す" do
      sandbox.recipe("wt_stop() { return 1; }\n")
      sandbox.wt("new", "feat/x")
      expect_stops sandbox.wt("rm", "feat/x"), "wt_stop failed"
      expect(sandbox.wt("rm", "-f", "feat/x")).to be_success
    end

    it "main のブランチは断り、main を残す" do
      expect_stops sandbox.wt("rm", "-f", "main"), "no worktree for branch main"
      expect(File.directory?(File.join(sandbox.main, ".git"))).to be true
    end
  end

  requirement "失敗したら、理由を言って止まり、直して続けられるように worktree は残す" do
    it "wt_prepare が失敗したら止まり、理由を出し、worktree は残す" do
      sandbox.recipe("wt_prepare() { echo boom >&2; return 1; }\n")
      result = sandbox.wt("new", "feat/x")
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include "boom"
      expect(result.stderr).to include "setup failed"
      expect(File.directory?(sandbox.worktree_folder("feat-x"))).to be true
    end

    it "wt_start が失敗したらそう言う" do
      sandbox.recipe("wt_start() { return 1; }\n")
      expect_stops sandbox.wt("start"), "wt_start failed"
    end

    it "ブランチに worktree がもうあれば止まる" do
      sandbox.wt("new", "feat/x")
      expect_stops sandbox.wt("new", "feat/x"), "already has a worktree"
    end

    it "2つのブランチが同じフォルダ名になるなら止まり、ブランチも作らない" do
      sandbox.wt("new", "feat/x")
      expect_stops sandbox.wt("new", "feat-x"), "already exists"
      expect(sandbox.repo_git("branch", "--list", "feat-x")).to eq ""
    end

    it "start と stop は知らないブランチで止まる" do
      %w[start stop].each { |command| expect_stops sandbox.wt(command, "nope"), "no worktree for branch", command }
    end

    it "rm と path は知らないブランチで止まる" do
      [["rm", "nope"], ["path", "nope"]].each { |args| expect_stops sandbox.wt(*args), "no worktree for branch", args }
    end

    it "git のリポジトリの外では止まる" do
      outside = File.join(sandbox.root, "plain")
      FileUtils.mkdir_p(outside)
      expect_stops sandbox.wt("ls", cwd: outside), "run this inside a git repository"
    end

    it "引数が違えば使い方を出して止まる" do
      [%w[new], %w[new -b], %w[new a b], %w[rm], %w[path], %w[copy-from-main], %w[free-port], %w[free-port x], %w[info], %w[info url], %w[info =x], %w[nonsense], %w[ls extra], %w[start a b], %w[stop a b], %w[rm --help], %w[ls --version], %w[new -v x]].each do |args|
        result = sandbox.wt(*args)
        expect(result.exit_code).to eq(1), args.inspect
        expect(result.stderr).to match(/\Awt: usage: wt .*\n\z/), args.inspect
      end
    end

    it "--help は使い方を stdout に出す" do
      result = sandbox.wt("--help")
      expect(result).to be_success
      expect(result.stdout).to include "wt new <branch>"
    end
  end

  requirement "stdout は JSON だけで、進み具合は stderr に出す" do
    it "段階を stderr に出し、.wt.sh の出力は画面に出さない" do
      sandbox.recipe("wt_prepare() { echo installing; }\n")
      result = sandbox.wt("new", "feat/x")
      result.json
      expect(result.stderr).to include "wt: creating worktree: "
      expect(result.stderr).to include "wt: running wt_prepare (log: "
      expect(result.stderr).not_to include "installing"
    end

    it "rm も段階を stderr に出す" do
      sandbox.recipe("wt_stop() { :; }\n")
      sandbox.wt("new", "feat/x")
      result = sandbox.wt("rm", "feat/x")
      expect(result.stderr).to include "wt: running wt_stop (log: "
      expect(result.stderr).to include "wt: removing worktree: "
    end

    it "端末なら、wt_prepare の間ログの最後の行を出す" do
      sandbox.recipe("wt_prepare() { echo downloading-gems; sleep 2; }\n")
      result = sandbox.wt_on_a_terminal("new", "feat/x")
      expect(result).to be_success, result.stderr
      expect(result.json["branch"]).to eq "feat/x"
      expect(result.stderr).to match(/\d+s downloading-gems/)
    end
  end

  requirement "herdr の中だけ、フォーカスを動かさずに space を開け閉めする（Claude Code のシェル）" do
    it "new は space を開き、JSON だけを出す" do
      sandbox.herdr_has_spaces
      result = sandbox.wt_in_herdr("new", "feat/x")
      expect(result.json["branch"]).to eq "feat/x"
      expect(sandbox.herdr_actions).to eq ["do space.new --name feat/x --folder #{sandbox.worktree_folder('feat-x')} --focus false"]
    end

    it "rm は、その worktree の space だけを閉じる" do
      sandbox.herdr_has_spaces
      sandbox.wt("new", "feat/x")
      expect(sandbox.wt_in_herdr("rm", "feat/x")).to be_success
      expect(sandbox.herdr_actions).to eq ["do space.close --id sp-task --confirmed true"]
    end

    it "失敗した rm は space を残す" do
      sandbox.herdr_has_spaces
      sandbox.wt("new", "feat/x")
      sandbox.touch(File.join(sandbox.worktree_folder("feat-x"), "dirty.txt"))
      expect(sandbox.wt_in_herdr("rm", "feat/x")).not_to be_success
      expect(sandbox.herdr_actions).to be_empty
    end

    it "herdr の外では space に触らない" do
      sandbox.herdr_has_spaces
      sandbox.wt("new", "feat/x")
      sandbox.wt("rm", "feat/x")
      expect(sandbox.herdr_actions).to be_empty
    end

    it "herdr-app が無ければ、HC_TERMINAL_ID があっても触らず new は成功する" do
      result = sandbox.wt_with_path("/usr/bin:/bin", "new", "feat/x", env: { "HC_TERMINAL_ID" => "t1" })
      expect(result).to be_success, result.output
      expect(sandbox.calls("herdr-app")).to be_empty
    end
  end

  requirement "人のシェル（zsh の wt 関数）でも同じに動き、rm の後の居場所を正しくする" do
    it "herdr の中の new は、フォーカスを動かさずに space を開き、JSON も出す" do
      sandbox.herdr_has_spaces
      result = sandbox.zsh("wt new feat/x", in_herdr: true)
      expect(result.json["branch"]).to eq "feat/x"
      expect(sandbox.herdr_actions).to eq ["do space.new --name feat/x --folder #{sandbox.worktree_folder('feat-x')} --focus false"]
    end

    it "herdr の中の rm は、その worktree の space だけを閉じる" do
      sandbox.herdr_has_spaces
      sandbox.wt("new", "feat/x")
      sandbox.zsh("wt rm feat/x", in_herdr: true)
      expect(sandbox.herdr_actions).to eq ["do space.close --id sp-task --confirmed true"]
    end

    it "失敗した rm は space を残す" do
      sandbox.herdr_has_spaces
      sandbox.wt("new", "feat/x")
      sandbox.touch(File.join(sandbox.worktree_folder("feat-x"), "dirty.txt"))
      sandbox.zsh("wt rm feat/x", in_herdr: true)
      expect(sandbox.herdr_actions).to be_empty
    end

    it "herdr の外では space に触らない" do
      sandbox.herdr_has_spaces
      sandbox.zsh("wt new feat/x && wt rm feat/x")
      expect(sandbox.herdr_actions).to be_empty
    end

    it "worktree の中から rm すると、main のフォルダに移る" do
      sandbox.wt("new", "feat/x")
      subfolder = File.join(sandbox.worktree_folder("feat-x"), "sub")
      FileUtils.mkdir_p(subfolder)
      expect(rm_from(subfolder, "-f", "feat/x")).to eq ["0", sandbox.main]
      expect(File.exist?(sandbox.worktree_folder("feat-x"))).to be false
    end

    it "失敗した rm は、元のフォルダに残る" do
      sandbox.wt("new", "feat/x")
      sandbox.touch(File.join(sandbox.worktree_folder("feat-x"), "dirty.txt"))
      expect(rm_from(sandbox.worktree_folder("feat-x"), "feat/x")).to eq ["1", sandbox.worktree_folder("feat-x")]
    end

    it "ほかの worktree から rm しても移らない" do
      sandbox.wt("new", "feat/x")
      sandbox.wt("new", "feat/x-2")
      expect(rm_from(sandbox.worktree_folder("feat-x-2"), "feat/x")).to eq ["0", sandbox.worktree_folder("feat-x-2")]
      expect(File.exist?(sandbox.worktree_folder("feat-x"))).to be false
    end
  end
end
