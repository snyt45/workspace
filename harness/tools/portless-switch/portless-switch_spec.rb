require_relative "../../spec_helper"
require_relative "../../../test/support/portless_switch_sandbox"

RSpec.part do
  let(:sandbox) { PortlessSwitchSandbox.new }
  after { sandbox.cleanup }

  def app(worktree, started:) = sandbox.route("#{worktree}.api.localhost").merge("registeredAt" => started)

  requirement "<name> だけなら、その名前の動いている worktree から fzf で選んだ1つへ、ホスト名で向ける" do
    it "その名前の worktree だけを並べる" do
      sandbox.running(sandbox.route("b.api.localhost"), sandbox.route("a.api.localhost"), sandbox.route("a.web.localhost"), sandbox.route("api.localhost"))

      expect(sandbox.menu_shown_for("api")).to eq ["  a   http://a.api.localhost", "  b   http://b.api.localhost"]
    end

    it "選んだ worktree へ、プロキシを通してホスト名で向ける" do
      sandbox.running(sandbox.route("a.api.localhost"))
      sandbox.fzf_picks("a")

      result = sandbox.switch("api")

      expect(result.stdout).to eq "http://api.localhost -> http://a.api.localhost\n"
      expect(sandbox.aliases).to eq [%w[alias api 80 --upstream http://a.api.localhost]]
    end

    it "点を含む名前でも動く" do
      sandbox.running(sandbox.route("a.api.toypo.localhost"), sandbox.route("a.web.toypo.localhost"))
      sandbox.fzf_picks("a")

      sandbox.switch("api.toypo")

      expect(sandbox.aliases).to eq [%w[alias api.toypo 80 --upstream http://a.api.toypo.localhost]]
    end

    it "名前を見出しとプロンプトに出し、どこへ向けるかを聞く" do
      sandbox.running(sandbox.route("a.api.localhost"))

      expect(sandbox.header_shown_for("api")).to eq ["Point http://api.localhost at:"]
      expect(sandbox.prompt_shown_for("api")).to eq "api> "
    end

    it "名前がまだどこにも向いていなければ、印を付けない" do
      sandbox.running(sandbox.route("a.api.localhost"))

      expect(sandbox.menu_shown_for("api")).to eq ["  a   http://a.api.localhost"]
    end

    it "今の向き先を先頭に置き、● だけで示す" do
      sandbox.running(sandbox.api_pointing_at("b.api.localhost"), sandbox.route("a.api.localhost"), sandbox.route("b.api.localhost"))

      expect(sandbox.menu_shown_for("api")).to eq ["● b   http://b.api.localhost", "  a   http://a.api.localhost"]
    end

    it "今の向き先が並びに無ければ、見出しでそれを言う" do
      sandbox.running(sandbox.api_pointing_at("gone.api.localhost"), sandbox.route("a.api.localhost"))

      expected = ["Point http://api.localhost at:", "(now: http://gone.api.localhost, which is not listed)"]
      expect(sandbox.header_shown_for("api")).to eq expected
    end
  end

  requirement "<name> <worktree か URL> は、fzf を出さずにそこへ向ける" do
    it "worktree の名前なら、そのホスト名へ向ける" do
      sandbox.running(sandbox.route("a.api.localhost"), sandbox.route("b.api.localhost"))

      result = sandbox.switch("api", "b")

      expect(result.stdout).to eq "http://api.localhost -> http://b.api.localhost\n"
      expect(sandbox.aliases).to eq [%w[alias api 80 --upstream http://b.api.localhost]]
    end

    it "localhost の URL は、何も動いていなくてもそのポートへ向ける" do
      result = sandbox.switch("api.toypo", "http://localhost:3000")

      expect(result.stdout).to eq "http://api.toypo.localhost -> http://localhost:3000\n"
      expect(sandbox.aliases).to eq [%w[alias api.toypo 3000]]
    end

    it "ほかのホストの URL は upstream にする" do
      sandbox.switch("api", "http://dev.local:8080/")

      expect(sandbox.aliases).to eq [%w[alias api 80 --upstream http://dev.local:8080]]
    end
  end

  requirement "<name> --stopped <worktree> は、止めた worktree に向いていたときだけ、向き先を移す" do
    it "向いていた worktree を止めたら、残りで一番新しく起動したものへ向ける" do
      sandbox.running(sandbox.api_pointing_at("b.api.localhost"), app("main", started: 1), app("a", started: 3),
                      app("c", started: 2), app("b", started: 4))

      result = sandbox.switch("api", "--stopped", "b")

      expect(result.stdout).to eq "http://api.localhost -> http://a.api.localhost\n"
      expect(sandbox.aliases).to eq [%w[alias api 80 --upstream http://a.api.localhost]]
    end

    it "ほかに動いていなければ、向き先を消す" do
      sandbox.running(sandbox.api_pointing_at("b.api.localhost"), app("b", started: 1))

      result = sandbox.switch("api", "--stopped", "b")

      expect(result.stdout).to eq "http://api.localhost -> (not set)\n"
      expect(sandbox.aliases).to eq [%w[alias --remove api]]
    end

    it "ほかを向いているか、どこも向いていなければ何も変えない" do
      sandbox.running(sandbox.api_pointing_at("a.api.localhost"), app("a", started: 1), app("b", started: 2))
      expect(sandbox.switch("api", "--stopped", "b").exit_code).to eq 0
      sandbox.running(app("a", started: 1))
      expect(sandbox.switch("api", "--stopped", "a").exit_code).to eq 0

      expect(sandbox.aliases).to be_empty
    end
  end

  requirement "引数なしは、向けた名前と worktree が動いている名前を、今の向き先と並べる" do
    it "名前ごとに今の向き先を並べる" do
      sandbox.running(sandbox.alias_to_port("web.toypo.localhost", 3001), sandbox.api_pointing_at("a.api.localhost"),
                      sandbox.route("a.api.localhost"), sandbox.route("a.lma.toypo.localhost"), sandbox.route("myapp.localhost"))

      expect(sandbox.switch.stdout).to eq <<~TEXT
        http://api.localhost       -> http://a.api.localhost
        http://lma.toypo.localhost -> (not set)
        http://web.toypo.localhost -> http://localhost:3001
      TEXT
    end

    it "何も無ければそう言う" do
      result = sandbox.switch

      expect(result.exit_code).to eq 0
      expect(result.stdout).to eq "no names yet: none points anywhere and no worktree is running\n"
    end
  end

  requirement "向けられないときは、理由を stderr に出して exit 1 で終わり、何も変えない" do
    it "動いている worktree が無ければそう言う" do
      result = sandbox.switch("api")

      expect(result.exit_code).to eq 1
      expect(result.stderr).to include "no running worktree of http://api.localhost"
      expect(sandbox.aliases).to be_empty
    end

    it "動いていない worktree の名前を渡せばそう言う" do
      sandbox.running(sandbox.route("a.api.localhost"))

      result = sandbox.switch("api", "gone")

      expect(result.exit_code).to eq 1
      expect(result.stderr).to include "gone is not a running worktree of http://api.localhost"
      expect(sandbox.aliases).to be_empty
    end

    it "fzf を閉じれば、何も出さずに終わる" do
      sandbox.running(sandbox.route("a.api.localhost"))
      sandbox.fzf_is_closed

      result = sandbox.switch("api")

      expect(result.exit_code).to eq 1
      expect(result.stderr).to eq ""
      expect(sandbox.aliases).to be_empty
    end

    it "portless が失敗したら、そう言う" do
      sandbox.portless_fails

      result = sandbox.switch("api")

      expect(result.exit_code).to eq 1
      expect(result.stderr).to include "portless-switch: portless list failed"
    end

    it "引数が違えば、使い方を出す" do
      [["api", "a", "b"], ["--verbose"], ["api", "--verbose"], ["api", "https://example.com"], ["api", "http://localhost:3000/path"]].each do |args|
        result = sandbox.switch(*args)

        expect(result.exit_code).to eq(1), args.inspect
        expect(result.stderr).to include("portless-switch: usage: portless-switch [<name>"), args.inspect
        expect(sandbox.aliases).to be_empty, args.inspect
      end
    end
  end

  requirement "-h と --help で使い方が分かる" do
    it "使い方を stdout に出して exit 0" do
      ["-h", "--help"].each do |option|
        result = sandbox.switch(option)

        expect(result.exit_code).to eq(0), option
        expect(result.stdout).to include("usage: portless-switch [<name>"), option
      end
    end
  end

  requirement "bin/bin のリンク越しでも動く（wt はそのフォルダを PATH に足して呼ぶ）" do
    it "bin/bin/portless-switch は harness の本体へ張った相対リンクで、リンク越しでも使い方が出る" do
      link = File.join(PortlessSwitchSandbox::DOTFILES, "bin/bin/portless-switch")
      expect(File.symlink?(link)).to be true
      expect(File.readlink(link)).to eq "../../harness/tools/portless-switch/portless-switch"
      result = sandbox.run([link, "--help"])
      expect(result.exit_code).to eq 0
      expect(result.stdout).to include "usage: portless-switch [<name>"
    end
  end
end
