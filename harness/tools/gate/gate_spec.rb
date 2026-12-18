require_relative "../../spec_helper"
require_relative "../../../test/support/gate_sandbox"

RSpec.part do
  let(:sandbox) { GateSandbox.new }
  after { sandbox.cleanup }

  def expect_fails(result, says)
    expect(result).not_to be_success, result.output
    expect(result.output).to include(says)
  end

  requirement "ok の前に見せた差分から1行でも変わっていたら、コミットしない" do
    it "check で見せた差分のままなら、範囲のファイルを add して決めたメッセージでコミットし、閉じる" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.edit("app/new.txt")
      sandbox.gate("check")
      result = sandbox.gate("ok")
      expect(result).to be_success, result.output
      expect(sandbox.subject).to eq GateSandbox::MESSAGE
      expect(sandbox.git(sandbox.repo, "status", "--porcelain")).to eq ""
      expect_fails sandbox.gate("check"), "開いていない"
    end

    it "check の後に差分が変わると、コミットしない" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      before = sandbox.head
      sandbox.edit("app/a.txt", "変えた")
      expect_fails sandbox.gate("ok"), "見せた差分と今の差分が違う"
      expect(sandbox.head).to eq before
    end

    it "check の後に別のコミットが入ると、コミットしない" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      sandbox.edit("doc/readme.txt", "別のコミット")
      sandbox.git(sandbox.repo, "commit", "-q", "-am", "割り込み")
      before = sandbox.head
      expect_fails sandbox.gate("ok"), "HEAD が進んでいる"
      expect(sandbox.head).to eq before
    end

    it "コミットが増えると落ちる" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.git(sandbox.repo, "commit", "-q", "-am", "勝手")
      sandbox.edit("app/b.txt")
      expect_fails sandbox.gate("check"), "HEAD が進んでいる"
    end
  end

  requirement "決めたファイルの外を触っていたら、見せる前に止まる" do
    it "範囲内だけ触っていれば通り、差分を出す" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.edit("app/sub/new.txt")
      result = sandbox.gate("check")
      expect(result).to be_success, result.output
      expect(result.stdout).to include("app/a.txt")
      expect(result.stdout).to include("app/sub/new.txt")
    end

    it "範囲外（未追跡も）を触ると落ちる" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.edit("doc/new.txt")
      expect_fails sandbox.gate("check"), "範囲外: doc/new.txt"
    end
  end

  requirement "範囲の中のファイルの削除と移動も、見せた差分のままコミットできる" do
    it "ステージ済みの削除（git rm）を、check が差分に出し、ok がコミットする" do
      sandbox.start("app/**")
      sandbox.git(sandbox.repo, "rm", "-q", "app/a.txt")
      checked = sandbox.gate("check")
      expect(checked).to be_success, checked.output
      expect(checked.stdout).to include("app/a.txt")
      result = sandbox.gate("ok")
      expect(result).to be_success, result.output
      expect(sandbox.git(sandbox.repo, "show", "--name-status", "--format=").strip).to eq "D\tapp/a.txt"
      expect(sandbox.git(sandbox.repo, "status", "--porcelain")).to eq ""
    end

    it "ステージしていない削除も、コミットする" do
      sandbox.start("app/**")
      File.delete(sandbox.path("repo/app/a.txt"))
      sandbox.gate("check")
      expect(sandbox.gate("ok")).to be_success
      expect(sandbox.git(sandbox.repo, "show", "--name-status", "--format=").strip).to eq "D\tapp/a.txt"
    end

    it "git mv の移動は、移動元と移動先の両方をコミットする" do
      sandbox.start("app/**")
      sandbox.git(sandbox.repo, "mv", "app/a.txt", "app/b.txt")
      checked = sandbox.gate("check")
      expect(checked).to be_success, checked.output
      expect(checked.stdout).to include("a.txt => b.txt")
      result = sandbox.gate("ok")
      expect(result).to be_success, result.output
      expect(sandbox.git(sandbox.repo, "show", "--name-status", "--format=").strip).to eq "R100\tapp/a.txt\tapp/b.txt"
      expect(sandbox.git(sandbox.repo, "status", "--porcelain")).to eq ""
    end

    it "範囲の外の削除は、check で止まる" do
      sandbox.start("app/**")
      sandbox.git(sandbox.repo, "rm", "-q", "doc/readme.txt")
      sandbox.edit("app/a.txt")
      expect_fails sandbox.gate("check"), "範囲外: doc/readme.txt"
    end
  end

  requirement "始める前からあった変更は、コミットに混ぜない" do
    it "今ある変更は持ち込みとして外し、範囲外でも落ちず、コミットにも入らない" do
      sandbox.edit("doc/readme.txt", "持ち込み")
      sandbox.edit("memo.txt", "未追跡の持ち込み")
      expect(sandbox.start("app/**").stdout).to include("持ち込み")
      sandbox.edit("app/a.txt")
      expect(sandbox.gate("check")).to be_success
      expect(sandbox.gate("ok")).to be_success
      expect(sandbox.git(sandbox.repo, "show", "--name-only", "--format=").strip).to eq "app/a.txt"
      expect(sandbox.git(sandbox.repo, "status", "--porcelain")).to include("doc/readme.txt")
    end

    it "ステージ済みの持ち込みも、コミットに入らない" do
      sandbox.edit("doc/readme.txt", "持ち込み")
      sandbox.git(sandbox.repo, "add", "doc/readme.txt")
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      sandbox.gate("ok")
      expect(sandbox.git(sandbox.repo, "show", "--name-only", "--format=").strip).to eq "app/a.txt"
    end

    it "持ち込みのファイルをまとまりの中で触ると、check と ok で止まる" do
      sandbox.edit("doc/readme.txt", "持ち込み")
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      sandbox.edit("doc/readme.txt", "触った")
      expect_fails sandbox.gate("ok"), "持ち込みのファイルを触っている: doc/readme.txt"
      expect_fails sandbox.gate("check"), "持ち込みのファイルを触っている: doc/readme.txt"
    end
  end

  requirement "検査が1つでも落ちていたら、コミットしない" do
    it "--run が1つでも失敗すれば落ち、どれかを言う" do
      sandbox.start("app/**", runs: ["true", "false"])
      sandbox.edit("app/a.txt")
      expect_fails sandbox.gate("check"), "run 失敗: false"
    end

    it "差分が空なら落ちる" do
      sandbox.start("app/**")
      expect_fails sandbox.gate("check"), "差分が空"
    end

    it "check が通っていなければコミットしない" do
      sandbox.start("app/**", runs: ["false"])
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      expect_fails sandbox.gate("ok"), "check が通っていない"
    end

    it "git が失敗したことを理由に出して止まる" do
      expect_fails sandbox.run([GateSandbox::GATE, "check"]), "git rev-parse が失敗"
    end
  end

  requirement "1つ終えるかやめるまで、次を始められない" do
    it "すでに開いていれば、もう1つは始めない" do
      sandbox.start("app/**")
      expect_fails sandbox.start("app/**"), "すでに"
    end

    it "範囲かメッセージが無ければ始めない" do
      expect_fails sandbox.start, "glob"
      expect_fails sandbox.start("app/**", message: ""), "--msg"
    end

    it "開いていなければ言う" do
      expect_fails sandbox.gate("check"), "開いていない"
    end

    it "記録を捨て、作業ツリーはそのまま" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      expect(sandbox.gate("abort")).to be_success
      expect(sandbox.git(sandbox.repo, "status", "--porcelain").strip).to eq "M app/a.txt"
    end

    it "閉じた後は、start がまた開ける" do
      sandbox.start("app/**")
      sandbox.gate("abort")
      expect(sandbox.start("app/**")).to be_success
    end
  end

  requirement "始めた後でも、範囲を足すだけならできる（狭めない・検査やメッセージは変えない）" do
    it "widen で足した所の変更は、範囲内として check を通り、ok でコミットされる" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.edit("doc/readme.txt", "足す")
      expect_fails sandbox.gate("check"), "範囲外: doc/readme.txt"
      expect(sandbox.gate("widen", "doc/**")).to be_success
      expect(sandbox.gate("check")).to be_success
      expect(sandbox.gate("ok")).to be_success
      expect(sandbox.git(sandbox.repo, "show", "--name-only", "--format=").split("\n").sort).to eq ["app/a.txt", "doc/readme.txt"]
    end

    it "widen の前に通した check は無効になり、見せた差分だけをコミットする守りは崩れない" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      sandbox.gate("widen", "doc/**")
      before = sandbox.head
      expect_fails sandbox.gate("ok"), "check が通っていない"
      expect(sandbox.head).to eq before
    end

    it "足した所に持ち込みがあれば、混ぜずに対象外のまま知らせる" do
      sandbox.edit("doc/readme.txt", "持ち込み")
      sandbox.start("app/**")
      result = sandbox.gate("widen", "doc/**")
      expect(result.output).to include("持ち込み（対象外のまま）: doc/readme.txt")
      sandbox.edit("app/a.txt")
      sandbox.gate("check")
      sandbox.gate("ok")
      expect(sandbox.git(sandbox.repo, "show", "--name-only", "--format=").strip).to eq "app/a.txt"
      expect(sandbox.git(sandbox.repo, "status", "--porcelain")).to include("doc/readme.txt")
    end

    it "足しても、前の範囲・検査コマンド・メッセージはそのまま" do
      sandbox.start("app/**", runs: ["false"])
      sandbox.gate("widen", "doc/**")
      sandbox.edit("app/a.txt")
      expect_fails sandbox.gate("check"), "run 失敗: false"
      sandbox.edit("other/x.txt")
      expect_fails sandbox.gate("check"), "範囲外: other/x.txt"
    end

    it "開いていなければ、glob が無ければ、言って落ちる" do
      expect_fails sandbox.gate("widen", "doc/**"), "開いていない"
      sandbox.start("app/**")
      expect_fails sandbox.gate("widen"), "glob"
    end
  end

  requirement "触った場所に合う検査は、書き忘れても check で走る" do
    def ran = File.exist?(sandbox.path("ran.log")) ? File.read(sandbox.path("ran.log")).lines.size : 0
    def logging(name) = "echo #{name} >> #{sandbox.path('ran.log')}"

    it ".gate の行の glob に当たる変更があれば、その行の検査が走り、落ちれば check も落ちる" do
      sandbox.write("repo/.gate", "app/** #{logging('app')}\nbad/** false\n")
      sandbox.start("app/**", "bad/**")
      sandbox.edit("app/a.txt")
      expect(sandbox.gate("check")).to be_success
      expect(ran).to eq 1
      sandbox.edit("bad/x.txt")
      expect_fails sandbox.gate("check"), "run 失敗: false"
    end

    it "当たらない行の検査は走らない" do
      sandbox.write("repo/.gate", "doc/** #{logging('doc')}\n")
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      expect(sandbox.gate("check")).to be_success
      expect(ran).to eq 0
    end

    it "同じコマンドは、行が重なっても --run と同じでも1回だけ走る" do
      command = logging("same")
      sandbox.write("repo/.gate", "app/** #{command}\napp/a.txt #{command}\n")
      sandbox.start("app/**", runs: [command])
      sandbox.edit("app/a.txt")
      expect(sandbox.gate("check")).to be_success
      expect(ran).to eq 1
    end

    it "走らせた検査と秒数を出す" do
      sandbox.write("repo/.gate", "app/** true\n")
      sandbox.start("app/**", runs: ["true"])
      sandbox.edit("app/a.txt")
      result = sandbox.gate("check")
      expect(result.stdout).to match(/検査: true \(\d+\.\d秒\)/)
      expect(result.stdout.scan("検査: true").size).to eq 1
    end

    it "コメントと空行は読まない" do
      sandbox.write("repo/.gate", "# 見出し\n\napp/** #{logging('app')}\n")
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      expect(sandbox.gate("check")).to be_success
      expect(ran).to eq 1
    end

    it ".gate が無ければ、今までどおり --run だけが走る" do
      sandbox.start("app/**", runs: [logging("run")])
      sandbox.edit("app/a.txt")
      expect(sandbox.gate("check")).to be_success
      expect(ran).to eq 1
    end
  end

  requirement "秘密情報が入っていたら、コミットしない" do
    it "秘密情報があると、コミットしない" do
      token = GateSandbox::FAKE_TOKEN
      sandbox.start("app/**")
      sandbox.edit("app/a.txt", "TOKEN = \"#{token}\"\n")
      sandbox.edit("app/new.txt", "TOKEN = \"#{token}\"\n")
      before = sandbox.head
      checked = sandbox.gate("check")
      expect_fails checked, "秘密情報: app/a.txt:1"
      expect(checked.output).to include("秘密情報: app/new.txt:1")
      expect(checked.output).not_to include(token)
      expect_fails sandbox.gate("ok"), "check が通っていない"
      expect(sandbox.head).to eq before
    end

    it "秘密情報を調べられないと、コミットしない" do
      sandbox.start("app/**")
      sandbox.edit("app/a.txt")
      expect_fails sandbox.gate("check", env: { "PATH" => "/usr/bin:/bin", "HOME" => sandbox.root }), "秘密情報を調べられなかった"
      expect_fails sandbox.gate("ok"), "check が通っていない"
    end
  end
end
