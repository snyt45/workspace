require_relative "../../spec_helper"
require_relative "../../../test/support/peek_agent_sandbox"

RSpec.part do
  let(:sandbox) { PeekAgentSandbox.new }
  after { sandbox.cleanup }

  let(:lead) { sandbox.terminal("t1", where: "app / lead", label_name: "wren", status: "done", title: "リード") }
  let(:worker) { sandbox.terminal("t2", where: "app / workers app", label_name: "fizz", status: "working", title: "作業") }
  let(:shell) { sandbox.terminal("t3", where: "app / 1", agent: "zsh") }
  let(:background) { sandbox.terminal("t6", name: "feat-rails", agent: "env") }

  requirement "選んだ claude の端末だけを映す（シェルや裏の端末、自分自身は映さない）" do
    it "fzf で選んだ端末に、さかのぼれる行数を付けて attach する" do
      sandbox.hc_knows(lead, worker)
      sandbox.fzf_picks("fizz")

      sandbox.peek_agent

      expect(sandbox.attach_calls).to eq [%w[attach --history 3000 t2]]
    end

    it "claude の端末だけ出す（シェルや裏の端末は出さない）" do
      sandbox.hc_knows(lead, shell, background)

      sandbox.peek_agent

      expect(sandbox.menu.size).to eq 1
    end

    it "自分自身の端末と、終わった端末は出さない" do
      sandbox.hc_knows(lead, worker, sandbox.terminal("t4", where: "x", state: "exited"))

      sandbox.peek_agent(env: { "HC_TERMINAL_ID" => "t2" })

      expect(sandbox.menu.size).to eq 1
      expect(sandbox.menu.first).to include("wren")
    end

    it "fzf を閉じたら、何も映さずに終わる" do
      sandbox.hc_knows(lead)

      result = sandbox.peek_agent

      expect(result.exit_code).to eq 1
      expect(sandbox.attach_calls).to be_empty
    end

    it "見られる端末が無ければ失敗する" do
      sandbox.hc_knows

      result = sandbox.peek_agent

      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("no live terminal")
    end

    context "名前か番号を渡したとき" do
      before { sandbox.hc_knows(lead, worker, sandbox.terminal("t5", name: "main-api")) }

      it "シェルや裏の端末は、名前や番号で指しても見つからない" do
        sandbox.hc_knows(lead, shell, background)

        expect(sandbox.peek_agent("t3").exit_code).to eq 1
        expect(sandbox.peek_agent("feat-rails").exit_code).to eq 1
        expect(sandbox.attach_calls).to be_empty
      end

      it "札の name で attach する（fzf は出さない）" do
        sandbox.peek_agent("wren")

        expect(sandbox.attach_calls).to eq [%w[attach --history 3000 t1]]
        expect(sandbox.menu).to be_empty
      end

      it "番号でも、hc の名前でも attach する" do
        sandbox.peek_agent("t2")
        sandbox.peek_agent("main-api")

        expect(sandbox.attach_calls).to eq [%w[attach --history 3000 t2], %w[attach --history 3000 t5]]
      end

      it "見つからなければ失敗する" do
        result = sandbox.peek_agent("nobody")

        expect(result.exit_code).to eq 1
        expect(result.stderr).to include("no live terminal called nobody")
        expect(sandbox.attach_calls).to be_empty
      end
    end
  end

  requirement "一覧を見るだけで、どの端末を開くか見分けられる" do
    it "1行に、状態・名前・役・space・title を並べ、番号は右の隠し列に置き、リードを先頭に寄せる" do
      sandbox.hc_knows(worker, shell, lead)

      sandbox.peek_agent

      expect(sandbox.menu.size).to eq 2
      expect(sandbox.plain_menu[0]).to match(/\Adone +wren +lead +app +リード\tt1\t/)
      expect(sandbox.plain_menu[1]).to match(/\Aworking +  fizz +worker +app +作業\tt2\t/)
    end

    it "同じ space の作業者を、リードのすぐ下に字下げして並べる。リードのいない space の作業者も最後に残す" do
      other_lead = sandbox.terminal("t7", where: "web / lead", label_name: "moss", status: "done", title: "別のリード")
      web_worker = sandbox.terminal("t8", where: "web / workers web", label_name: "kai", status: "working", title: "web の作業")
      orphan = sandbox.terminal("t9", where: "docs / workers docs", label_name: "pip", status: "working", title: "リード不在")
      sandbox.hc_knows(worker, web_worker, orphan, lead, other_lead)

      sandbox.peek_agent

      expect(sandbox.plain_menu.map { it[/(?:done|working) +(\S+)/, 1] }).to eq %w[wren fizz moss kai pip]
      expect(sandbox.plain_menu[1]).to match(/working +  fizz/)
      expect(sandbox.plain_menu[4]).to match(/working +  pip/)
    end

    it "状態が変わってからの経過を出し、終わった端末には、何をして終わったかを title の代わりに出す" do
      five_minutes_ago = ((Time.now.to_f - 300) * 1000).to_i
      done = sandbox.terminal("t1", where: "app / lead", label_name: "wren", status: "done", title: "リード", status_ms: five_minutes_ago, message: "テストを足した")
      sandbox.hc_knows(done, worker)

      sandbox.peek_agent

      expect(sandbox.plain_menu[0]).to match(/\Adone +5m +wren +lead +app +テストを足した\t/)
      expect(sandbox.plain_menu[1]).to match(/ fizz +worker +app +作業\t/)
    end

    it "選ぶ前に中身で見分けられるよう、右端の番号の画面の終わりを preview に出す" do
      sandbox.hc_knows(lead)

      sandbox.peek_agent

      expect(sandbox.fzf_options.find { it.start_with?("--preview=") }).to include("hc read --lines 40 {2}")
    end

    it "中身の枠の見出しに、選んでいる端末の「名前 · space」を出す" do
      sandbox.hc_knows(lead)

      sandbox.peek_agent

      expect(sandbox.menu.first.split("\t")[2]).to eq "wren · app"
      expect(sandbox.fzf_options.find { it.start_with?("--bind=") }).to include("transform-preview-label(printf ' %s ' {3})")
    end

    context "中身の画面" do
      it "枠に入る行数だけ、終わりから出す（最後の発言が最初に見える）" do
        expect(sandbox.preview_of("a\nb\nc\nd\ne\n", lines: 2)).to eq "d\ne\n"
      end

      it "終わりの空行と、入力欄から下（罫線・入力欄・ステータス行）を除き、最後の発言が見えるようにする" do
        rule = "─" * 20
        screen = "発言1\n最後の発言\n\n#{rule}\n❯ \n#{rule}\n  ⏵⏵ auto mode\n[hc] only its screen\n"

        expect(sandbox.preview_of(screen)).to eq "発言1\n最後の発言\n"
      end

      it "選択肢の ❯ は入力欄と見なさず、そのまま見せる（罫線が上に無い）" do
        screen = "実行しますか\n❯ 1. はい\n  2. いいえ\n\n\n"

        expect(sandbox.preview_of(screen)).to eq "実行しますか\n❯ 1. はい\n  2. いいえ\n"
      end

      it "入力欄が見つからなければ、終わりの空行だけ除いて見せる" do
        expect(sandbox.preview_of("a\nb\n\n\n")).to eq "a\nb\n"
      end
    end
  end

  requirement "-o は見るだけで、-r は読むだけで、映した端末に何も届けない" do
    it "-o は見るだけ（--observe）で attach する。名前なしは fzf、ありは fzf なし" do
      sandbox.hc_knows(lead, worker)
      sandbox.fzf_picks("fizz")

      sandbox.peek_agent("-o")
      sandbox.peek_agent("-o", "wren")

      expect(sandbox.attach_calls).to eq [%w[attach --observe t2], %w[attach --observe t1]]
    end

    it "-r は fzf で選んだ端末の、さかのぼった出力を nvim で読み取り専用で開く" do
      sandbox.hc_knows(lead, worker, screen: "line1\nline2\n")
      sandbox.fzf_picks("fizz")

      sandbox.peek_agent("-r")

      expect(sandbox.read_calls).to eq [%w[read --lines 3000 t2]]
      expect(sandbox.nvim_saw).to eq "line1\nline2\n"
      expect(sandbox.nvim_calls.first.first(2)).to eq ["-R", "+normal! G"]
      expect(sandbox.attach_calls).to be_empty
    end

    it "-r に名前を渡せば fzf を出さずに読む" do
      sandbox.hc_knows(lead, screen: "x\n")

      sandbox.peek_agent("-r", "wren")

      expect(sandbox.read_calls).to eq [%w[read --lines 3000 t1]]
      expect(sandbox.menu).to be_empty
    end

    it "-r で fzf を閉じたら、何も読まずに終わる" do
      sandbox.hc_knows(lead)

      expect(sandbox.peek_agent("-r").exit_code).to eq 1
      expect(sandbox.nvim_calls).to be_empty
    end
  end

  requirement "映している間だけ、このペインの端末に札 peek.origin を付け、終われば必ず消す" do
    let(:own) { { "HC_TERMINAL_ID" => "t9" } }

    it "attach している間だけ、映している番号を付ける（-o も同じ）" do
      sandbox.hc_knows(lead)

      sandbox.peek_agent("wren", env: own)
      sandbox.peek_agent("-o", "wren", env: own)

      one_time = [%w[label t9 peek.origin=t1], %w[label t9 peek.origin=]]
      calls = sandbox.hc_calls.select { %w[label attach].include?(it.first) }
      expect(calls.reject { it.first == "attach" }).to eq one_time * 2
      expect(calls.map(&:first)).to eq %w[label attach label label attach label]
    end

    it "ペインが閉じられて peek-agent が落ちるときも消す" do
      sandbox.hc_hangs_up_on_attach(lead)

      sandbox.peek_agent("wren", env: own)

      expect(sandbox.label_calls.last).to eq %w[label t9 peek.origin=]
    end

    it "HC_TERMINAL_ID が無ければ、何も付けない" do
      sandbox.hc_knows(lead)

      sandbox.peek_agent("wren", env: { "HC_TERMINAL_ID" => nil })

      expect(sandbox.label_calls).to be_empty
    end

    it "-r では付けない" do
      sandbox.hc_knows(lead)

      sandbox.peek_agent("-r", "wren", env: own)

      expect(sandbox.label_calls).to be_empty
    end
  end

  requirement "使い方を間違えたら、何も映さずに止まる" do
    it "--help に使い方と抜け方を出す" do
      result = sandbox.peek_agent("--help")

      expect(result.stdout).to include("peek-agent - ")
      expect(result.stdout).to include("Ctrl+")
      expect(result.stdout).to include("--observe")
    end

    it "知らない引数は usage を1行出して失敗する" do
      ["--x", "-r --x", "-o --x", "-r -o", "a b"].each do |args|
        result = sandbox.peek_agent(*args.split)

        expect(result.exit_code).to eq 1
        expect(result.stderr).to include("usage: peek-agent")
      end
    end

    it "hc が失敗すると失敗する" do
      sandbox.hc_fails

      expect(sandbox.peek_agent.exit_code).to eq 1
    end
  end
end
