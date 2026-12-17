require "minitest/autorun"
require_relative "../support/gate_sandbox"

describe "gate" do
  let(:sandbox) { GateSandbox.new }
  after { sandbox.cleanup }

  def assert_fails(result, says)
    refute result.success?, result.output
    assert_includes result.output, says
  end

  describe "start" do
    it "今ある変更は持ち込みとして外し、範囲外でも落ちず、コミットにも入らない" do
      sandbox.edit("doc/readme.txt", "持ち込み")
      sandbox.edit("memo.txt", "未追跡の持ち込み")
      assert_includes sandbox.start("app/**").stdout, "持ち込み"
      sandbox.edit("app/a.txt")
      assert sandbox.gate("check").success?
      assert sandbox.gate("ok").success?
      assert_equal "app/a.txt", sandbox.git(sandbox.repo, "show", "--name-only", "--format=").strip
      assert_includes sandbox.git(sandbox.repo, "status", "--porcelain"), "doc/readme.txt"
    end

    it "ステージ済みの持ち込みも、コミットに入らない" do
      sandbox.edit("doc/readme.txt", "持ち込み")
      sandbox.git(sandbox.repo, "add", "doc/readme.txt")
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      sandbox.gate("ok")
      assert_equal "app/a.txt", sandbox.git(sandbox.repo, "show", "--name-only", "--format=").strip
    end

    it "持ち込みのファイルをまとまりの中で触ると、check と ok で止まる" do
      sandbox.edit("doc/readme.txt", "持ち込み")
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      sandbox.edit("doc/readme.txt", "触った")
      assert_fails sandbox.gate("ok"), "持ち込みのファイルを触っている: doc/readme.txt"
      assert_fails sandbox.gate("check"), "持ち込みのファイルを触っている: doc/readme.txt"
    end

    it "すでに開いていれば、もう1つは始めない" do
      sandbox.start("app/**")
      assert_fails sandbox.start("app/**"), "すでに"
    end

    it "範囲かメッセージが無ければ始めない" do
      assert_fails sandbox.start, "glob"
      assert_fails sandbox.start("app/**", message: ""), "--msg"
    end
  end

  describe "check" do
    it "範囲内だけ触っていれば通り、差分を出す" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.edit("app/sub/new.txt")
      result = sandbox.gate("check")
      assert result.success?, result.output
      assert_includes result.stdout, "app/a.txt"
      assert_includes result.stdout, "app/sub/new.txt"
    end

    it "範囲外（未追跡も）を触ると落ちる" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.edit("doc/new.txt")
      assert_fails sandbox.gate("check"), "範囲外: doc/new.txt"
    end

    it "コミットが増えると落ちる" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.git(sandbox.repo, "commit", "-q", "-am", "勝手")
      sandbox.edit("app/b.txt")
      assert_fails sandbox.gate("check"), "HEAD が進んでいる"
    end

    it "--run が1つでも失敗すれば落ち、どれかを言う" do
      sandbox.start("app/**", runs: ["true", "false"])
      sandbox.edit("app/a.txt")
      assert_fails sandbox.gate("check"), "run 失敗: false"
    end

    it "差分が空なら落ちる" do
      sandbox.start("app/**")
      assert_fails sandbox.gate("check"), "差分が空"
    end

    it "開いていなければ言う" do
      assert_fails sandbox.gate("check"), "開いていない"
    end
  end

  describe "ok" do
    it "check で見せた差分のままなら、範囲のファイルを add して決めたメッセージでコミットし、閉じる" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.edit("app/new.txt")
      sandbox.gate("check")
      result = sandbox.gate("ok")
      assert result.success?, result.output
      assert_equal GateSandbox::MESSAGE, sandbox.subject
      assert_equal "", sandbox.git(sandbox.repo, "status", "--porcelain")
      assert_fails sandbox.gate("check"), "開いていない"
    end

    it "check の後に差分が変わると、コミットしない" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      before = sandbox.head
      sandbox.edit("app/a.txt", "変えた")
      assert_fails sandbox.gate("ok"), "見せた差分と今の差分が違う"
      assert_equal before, sandbox.head
    end

    it "check の後に別のコミットが入ると、コミットしない" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      sandbox.edit("doc/readme.txt", "別のコミット")
      sandbox.git(sandbox.repo, "commit", "-q", "-am", "割り込み")
      before = sandbox.head
      assert_fails sandbox.gate("ok"), "HEAD が進んでいる"
      assert_equal before, sandbox.head
    end

    it "秘密情報があると、コミットしない" do
      token = GateSandbox::FAKE_TOKEN
      sandbox.start("app/**")
      sandbox.edit("app/a.txt", "TOKEN = \"#{token}\"\n")
      sandbox.edit("app/new.txt", "TOKEN = \"#{token}\"\n")
      before = sandbox.head
      checked = sandbox.gate("check")
      assert_fails checked, "秘密情報: app/a.txt:1"
      assert_includes checked.output, "秘密情報: app/new.txt:1"
      refute_includes checked.output, token
      assert_fails sandbox.gate("ok"), "check が通っていない"
      assert_equal before, sandbox.head
    end

    it "秘密情報を調べられないと、コミットしない" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      assert_fails sandbox.gate("check", env: { "PATH" => "/usr/bin:/bin", "HOME" => sandbox.root }), "秘密情報を調べられなかった"
      assert_fails sandbox.gate("ok"), "check が通っていない"
    end

    it "check が通っていなければコミットしない" do
      sandbox.start("app/**", runs: ["false"])
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      assert_fails sandbox.gate("ok"), "check が通っていない"
    end
  end

  describe "git が使えないとき" do
    it "git が失敗したことを理由に出して止まる" do
      assert_fails sandbox.run([GateSandbox::GATE, "check"]), "git rev-parse が失敗"
    end
  end

  describe "abort" do
    it "記録を捨て、作業ツリーはそのまま" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      assert sandbox.gate("abort").success?
      assert_equal "M app/a.txt", sandbox.git(sandbox.repo, "status", "--porcelain").strip
    end

    it "閉じた後は、start がまた開ける" do
      sandbox.start("app/**")
      sandbox.gate("abort")
      assert sandbox.start("app/**").success?
    end
  end
end
