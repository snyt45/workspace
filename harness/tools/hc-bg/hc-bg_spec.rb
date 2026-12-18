require_relative "../../spec_helper"
require_relative "../../../test/support/hc_bg_sandbox"

RSpec.part do
  let(:sandbox) { HcBgSandbox.new }
  after { sandbox.cleanup }

  requirement "start した端末は、プロジェクトの札で hc に記録され、stop はその札の端末だけを片づける" do
    it "start は渡された名前の端末を、プロジェクトの札を付けて裏で起動し、名前を返す" do
      result = sandbox.hc_bg("start", "feat-foo-bar-web", "yarn", "start")

      expect(result.stdout).to eq "feat-foo-bar-web\n"
      expect(sandbox.hc_calls).to eq [sandbox.run_call("feat-foo-bar-web", sandbox.project, "yarn", "start")]
    end

    it "start を下のフォルダで打つと、札はプロジェクトのまま、そのフォルダで動かす" do
      subfolder = sandbox.folder("Feat-Foo_bar", "apps", "web")

      sandbox.hc_bg("start", "feat-foo-bar-web", "vite", cwd: subfolder)

      expect(sandbox.hc_calls).to eq [sandbox.run_call("feat-foo-bar-web", subfolder, "vite")]
    end

    it "git の外では、いまのフォルダがプロジェクトになる" do
      plain = sandbox.folder("plain")

      sandbox.hc_bg("start", "plain-web", "x", cwd: plain)

      expect(sandbox.hc_calls).to eq [sandbox.run_call("plain-web", plain, "x", label: "hc-bg=#{plain}")]
    end

    it "stop は、このプロジェクトで start した端末を止め、終わった物も含めて hc の記録から消す" do
      sandbox.hc_lists(live: ["t1"], all: ["t1", "t0"])

      result = sandbox.hc_bg("stop", cwd: sandbox.folder("Feat-Foo_bar", "apps"))

      expect(result.exit_code).to eq 0
      label = "hc-bg=#{sandbox.project}"
      expect(sandbox.hc_calls).to eq [["ls", "--json", "--label", label], %w[kill t1],
                                      ["ls", "--all", "--json", "--label", label], %w[rm t1], %w[rm t0]]
    end
  end

  requirement "restart は、hc-bg が起動した端末だけを、同じコマンド・場所・名前で起動し直す" do
    it "動いている端末を止め、同じコマンド・場所・名前で起動し直す" do
      argv = ["env", "HOSTS=.a,.b", "sh", "-c", "echo 'it works' $PORT"]
      sandbox.hc_knows(sandbox.terminal("t2", name: "feat-foo-bar-web", argv: argv))

      result = sandbox.hc_bg("restart", "feat-foo-bar-web")

      expect(result.stdout).to eq "feat-foo-bar-web\n"
      expect(sandbox.hc_calls.last(2)).to eq [%w[kill t2], sandbox.run_call("feat-foo-bar-web", sandbox.project, *argv)]
    end

    it "終わった端末は止めずに、アドレスの順でなく作った時刻がいちばん新しい物を起動し直す" do
      older_but_last_by_address = sandbox.terminal("tz", name: "feat-foo-bar-web", state: "finished", created_ms: 1, argv: ["old"])
      newer = sandbox.terminal("t10", name: "feat-foo-bar-web", state: "finished", created_ms: 2, argv: ["new"])
      sandbox.hc_knows(older_but_last_by_address, newer)

      sandbox.hc_bg("restart", "feat-foo-bar-web")

      expect(sandbox.hc_calls.map(&:first)).not_to include("kill")
      expect(sandbox.hc_calls.last).to eq sandbox.run_call("feat-foo-bar-web", sandbox.project, "new")
    end

    it "どのフォルダで打っても、名前で見つける" do
      sandbox.hc_knows(sandbox.terminal("t2", name: "feat-foo-bar-web"))

      result = sandbox.hc_bg("restart", "feat-foo-bar-web", cwd: sandbox.folder("elsewhere"))

      expect(result.exit_code).to eq 0
      expect(sandbox.hc_calls.last).to eq sandbox.run_call("feat-foo-bar-web", sandbox.project, "yarn")
    end

    it "引き継ぐ札は hc-bg の札だけ" do
      sandbox.hc_knows(sandbox.terminal("t2", name: "feat-foo-bar-web", labels: { "hc-bg" => sandbox.project, "wt" => "old" }))

      sandbox.hc_bg("restart", "feat-foo-bar-web")

      expect(sandbox.hc_calls.last).to eq sandbox.run_call("feat-foo-bar-web", sandbox.project, "yarn")
    end

    it "hc-bg が起動していない端末は起動し直さない" do
      sandbox.hc_knows(sandbox.terminal("t2", name: "feat-foo-bar-web", labels: { "wt" => "old" }))

      result = sandbox.hc_bg("restart", "feat-foo-bar-web")

      expect(result.exit_code).to eq 1
      expect(result.stderr).to include "nothing to restart"
      expect(sandbox.hc_calls.map(&:first)).not_to include("run")
    end
  end

  requirement "wait は、URL が答えるまで待ち、答えなければ端末の最後の出力を見せて失敗する" do
    it "URL が成功の状態で答えれば、そのまま終わる" do
      result = sandbox.hc_bg("wait", "feat-foo-bar-web", sandbox.answering_url)

      expect(result.exit_code).to eq 0
    end

    it "URL が HC_BG_WAIT_SECONDS 秒のうちに答えなければ、端末の最後の出力を見せて失敗する" do
      sandbox.hc_prints_on_read("Failed to start proxy.\n")

      result = sandbox.hc_bg("wait", "feat-foo-bar-web", HcBgSandbox::NOBODY_ANSWERS, env: { "HC_BG_WAIT_SECONDS" => "1" })

      expect(result.exit_code).to eq 1
      expect(result.stderr).to include "no answer at #{HcBgSandbox::NOBODY_ANSWERS}"
      expect(result.stderr).to include "Failed to start proxy."
      expect(sandbox.hc_calls).to eq [%w[read --lines 20 feat-foo-bar-web]]
    end
  end

  requirement "使い方と失敗は、stdout・stderr と終了コードで分かる" do
    it "端末を開けないと失敗する" do
      sandbox.hc_fails

      expect(sandbox.hc_bg("start", "feat-foo-bar-web", "yarn").exit_code).to eq 1
    end

    it "-h と --help は、使い方を stdout に出して exit 0" do
      ["-h", "--help"].each do |option|
        result = sandbox.hc_bg(option)

        expect(result.exit_code).to eq(0), option
        expect(result.stdout).to include("hc-bg start <name> <command>..."), option
      end
    end

    it "引数が違えば、hc-bg: usage を stderr に出して exit 1" do
      [[], ["start"], ["start", "web"], ["wait", "name"], ["restart"], ["nonsense"]].each do |args|
        result = sandbox.hc_bg(*args)

        expect(result.exit_code).to eq(1), args.inspect
        expect(result.stderr).to include("hc-bg: usage:"), args.inspect
      end
    end
  end

  requirement "bin/bin のリンク越しでも動く（wt はそのフォルダを PATH に足して呼ぶ）" do
    it "bin/bin/hc-bg は harness の本体へ張った相対リンクで、リンク越しでも使い方が出る" do
      link = File.join(HcBgSandbox::DOTFILES, "bin/bin/hc-bg")
      expect(File.symlink?(link)).to be true
      expect(File.readlink(link)).to eq "../../harness/tools/hc-bg/hc-bg"
      result = sandbox.run([link, "--help"])
      expect(result.exit_code).to eq 0
      expect(result.stdout).to include "hc-bg start <name> <command>..."
    end
  end
end
