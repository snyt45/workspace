require "minitest/autorun"
require_relative "../support/peek_sandbox"

describe "peek" do
  let(:sandbox) { PeekSandbox.new }
  after { sandbox.cleanup }

  let(:lead) { sandbox.terminal("t1", where: "app / lead", label_name: "wren", status: "done", title: "リード") }
  let(:worker) { sandbox.terminal("t2", where: "app / workers app", label_name: "fizz", status: "working", title: "作業") }
  let(:shell) { sandbox.terminal("t3", where: "app / 1", agent: "zsh") }
  let(:background) { sandbox.terminal("t6", name: "feat-rails", agent: "env") }

  describe "引数なし" do
    it "fzf で選んだ端末に、さかのぼれる行数を付けて attach する" do
      sandbox.hc_knows(lead, worker)
      sandbox.fzf_picks("fizz")

      sandbox.peek

      assert_equal [%w[attach --history 3000 t2]], sandbox.attach_calls
    end

    it "1行に、名前・役・space・状態・title を並べ、番号は右端に置き、リードを先頭に寄せる" do
      sandbox.hc_knows(worker, shell, lead)

      sandbox.peek

      assert_equal 2, sandbox.menu.size
      assert_match(/\Awren +lead +app +done +リード +t1\z/, sandbox.menu[0])
      assert_match(/\Afizz +worker +app +working +作業 +t2\z/, sandbox.menu[1])
    end

    it "既定ではシェルや裏の端末を出さない（claude-code だけ）" do
      sandbox.hc_knows(lead, shell, background)

      sandbox.peek

      assert_equal 1, sandbox.menu.size
    end

    it "-a ではシェルも裏の端末も出し、場所の無い裏の端末には [bg] を付ける" do
      sandbox.hc_knows(shell, background, lead)

      sandbox.peek("-a")

      assert_equal 3, sandbox.menu.size
      assert_match(/\Awren +lead /, sandbox.menu[0])
      assert_match(/\A- +- +app +- +t3\z/, sandbox.menu[1])
      assert_match(/\Afeat-rails +- +\[bg\] +- +t6\z/, sandbox.menu[2])
    end

    it "選ぶ前に中身で見分けられるよう、右端の番号の画面の終わりを preview に出す" do
      sandbox.hc_knows(lead)

      sandbox.peek

      assert_includes sandbox.fzf_options, "--preview=hc read --lines 40 {-1}"
    end

    it "自分自身の端末と、終わった端末は出さない" do
      sandbox.hc_knows(lead, worker, sandbox.terminal("t4", where: "x", state: "exited"))

      sandbox.peek(env: { "HC_TERMINAL_ID" => "t2" })

      assert_equal 1, sandbox.menu.size
      assert_includes sandbox.menu.first, "wren"
    end

    it "fzf を閉じたら、何も映さずに終わる" do
      sandbox.hc_knows(lead)

      result = sandbox.peek

      assert_equal 1, result.exit_code
      assert_empty sandbox.attach_calls
    end

    it "見られる端末が無ければ失敗する" do
      sandbox.hc_knows

      result = sandbox.peek

      assert_equal 1, result.exit_code
      assert_includes result.stderr, "no live terminal"
    end
  end

  describe "<名前か番号>" do
    it "シェルや裏の端末も、名前や番号で指せば -a なしで映す" do
      sandbox.hc_knows(lead, shell, background)

      sandbox.peek("t3")
      sandbox.peek("feat-rails")

      assert_equal [%w[attach --history 3000 t3], %w[attach --history 3000 t6]], sandbox.attach_calls
    end

    before { sandbox.hc_knows(lead, worker, sandbox.terminal("t5", name: "main-api")) }

    it "札の name で attach する（fzf は出さない）" do
      sandbox.peek("wren")

      assert_equal [%w[attach --history 3000 t1]], sandbox.attach_calls
      assert_empty sandbox.menu
    end

    it "番号でも、hc の名前でも attach する" do
      sandbox.peek("t2")
      sandbox.peek("main-api")

      assert_equal [%w[attach --history 3000 t2], %w[attach --history 3000 t5]], sandbox.attach_calls
    end

    it "見つからなければ失敗する" do
      result = sandbox.peek("nobody")

      assert_equal 1, result.exit_code
      assert_includes result.stderr, "no live terminal called nobody"
      assert_empty sandbox.attach_calls
    end
  end

  describe "-o" do
    it "見るだけ（--observe）で attach する。名前なしは fzf、ありは fzf なし" do
      sandbox.hc_knows(lead, worker)
      sandbox.fzf_picks("fizz")

      sandbox.peek("-o")
      sandbox.peek("-o", "wren")

      assert_equal [%w[attach --observe t2], %w[attach --observe t1]], sandbox.attach_calls
    end
  end

  describe "-r" do
    it "fzf で選んだ端末の、さかのぼった出力を nvim で読み取り専用で開く" do
      sandbox.hc_knows(lead, worker, screen: "line1\nline2\n")
      sandbox.fzf_picks("fizz")

      sandbox.peek("-r")

      assert_equal [%w[read --lines 3000 t2]], sandbox.read_calls
      assert_equal "line1\nline2\n", sandbox.nvim_saw
      assert_equal ["-R", "+normal! G"], sandbox.nvim_calls.first.first(2)
      assert_empty sandbox.attach_calls
    end

    it "-a と一緒に使える" do
      sandbox.hc_knows(shell, screen: "x\n")
      sandbox.fzf_picks("t3")

      sandbox.peek("-r", "-a")

      assert_equal [%w[read --lines 3000 t3]], sandbox.read_calls
    end

    it "名前を渡せば fzf を出さずに読む" do
      sandbox.hc_knows(lead, screen: "x\n")

      sandbox.peek("-r", "wren")

      assert_equal [%w[read --lines 3000 t1]], sandbox.read_calls
      assert_empty sandbox.menu
    end

    it "fzf を閉じたら、何も読まずに終わる" do
      sandbox.hc_knows(lead)

      assert_equal 1, sandbox.peek("-r").exit_code
      assert_empty sandbox.nvim_calls
    end
  end

  it "--help に使い方と抜け方を出す" do
    result = sandbox.peek("--help")

    assert_includes result.stdout, "peek - "
    assert_includes result.stdout, "Ctrl+"
    assert_includes result.stdout, "--observe"
  end

  it "知らない引数は usage を1行出して失敗する" do
    ["--x", "-r --x", "-o --x", "-r -o", "a b"].each do |args|
      result = sandbox.peek(*args.split)

      assert_equal 1, result.exit_code
      assert_includes result.stderr, "usage: peek"
    end
  end

  it "hc が失敗すると失敗する" do
    sandbox.hc_fails

    assert_equal 1, sandbox.peek.exit_code
  end
end
