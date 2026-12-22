require "fileutils"
require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

class PeekAgentWorld < Sandbox
  PEEK_AGENT = File.join(DOTFILES, "harness/tools/peek-agent/peek-agent")

  def initialize(terminals:, screens: {}, picked: nil, hc_fails: false, hc_then: "")
    super()
    FileUtils.ln_s(PEEK_AGENT, path("bin/peek-agent"))
    fake_command("hc", replies: replies_for(terminals, screens), exit_code: hc_fails ? 1 : 0, then_ruby: hc_then)
    fake_command("fzf", reads_input: true, picks: picked)
    fake_command("nvim", then_ruby: "print File.read(ARGV.last)")
  end

  def peek_agent(*args, env: {}) = run([PEEK_AGENT, *args], env: { "HC_TERMINAL_ID" => nil }.merge(env))

  def picker_rows = input("fzf").lines(chomp: true).map { it.gsub(/\e\[[\d;]*m/, "") }

  def preview(address, rows: 3)
    command = calls("fzf").last.find { it.start_with?("--preview=") }.delete_prefix("--preview=").sub("{2}", address)
    run(["sh", "-c", command], env: { "FZF_PREVIEW_LINES" => rows.to_s }).stdout
  end

  def hc_calls(name) = calls("hc").select { it.first == name }

  private

  def replies_for(terminals, screens)
    replies = { "ls --json" => { terminals: terminals.map { it.slice("address", "agent", "state", "where", "name", "status") } }.to_json }
    terminals.each do |terminal|
      address = terminal["address"]
      replies["get #{address} --json"] = { labels: terminal["labels"], title: terminal["title"], status_ms: terminal["status_ms"],
                                           status: { state: terminal["status"], msg: terminal["msg"] }.compact }.compact.to_json
    end
    screens.each { |address, lines| [40, 3000].each { replies["read --lines #{it} #{address}"] = lines.empty? ? "" : lines.join("\n") + "\n" } }
    replies
  end
end

RSpec.part do
  after { @world&.cleanup }

  def world(terminals, **options) = @world = PeekAgentWorld.new(terminals:, **options)

  def terminal(address, where:, name: nil, label: nil, status: "done", title: nil, status_ms: nil, msg: nil, agent: "claude-code", live: true)
    { "address" => address, "agent" => agent, "state" => live ? "live" : "exited", "where" => where, "name" => name, "status" => status,
      "labels" => label ? { "name" => label } : {}, "title" => title, "status_ms" => status_ms, "msg" => msg }.compact
  end

  def visible(row) = row.split("\t").first

  requirement "名前なしで打つと、peek-agent は、一覧で選んだ端末へ、さかのぼれる行数を付けて attach する" do
    it "一覧で選んだ端末に --history 3000 を付けて attach する" do
      w = world([terminal("t1", where: "app / lead", label: "wren", title: "リード"),
                 terminal("t2", where: "app / workers app", label: "fizz", status: "working", title: "作業")], picked: "t2")
      result = w.peek_agent
      expect(result.exit_code).to eq(0), result.output
      expect(w.hc_calls("attach")).to eq [%w[attach --history 3000 t2]]
    end
  end

  requirement "一覧に、peek-agent は、動いている claude の端末だけを、いまのペインの端末を除いて出す" do
    it "シェル・裏の端末・終わった端末と自分の端末を除く" do
      w = world([terminal("t1", where: "app / lead", label: "wren", title: "リード"),
                 terminal("t2", where: "app / workers app", label: "fizz", status: "working", title: "作業"),
                 terminal("t3", where: "app / 1", agent: "zsh"),
                 terminal("t4", where: "app / lead", label: "moss", live: false),
                 terminal("t6", where: "", name: "feat-rails", agent: "env")], picked: "t1")
      result = w.peek_agent(env: { "HC_TERMINAL_ID" => "t2" })
      expect(result.exit_code).to eq(0), result.output
      expect(w.picker_rows.map { it.split("\t")[1] }).to eq ["t1"]
    end
  end

  requirement "一覧で、peek-agent は、リードを先頭に、同じ space の作業者をすぐ下に字下げして並べる" do
    it "リードのいない space の作業者は最後に回し、作業者だけ字下げする" do
      w = world([terminal("t2", where: "app / workers app", label: "fizz", status: "working", title: "作業"),
                 terminal("t8", where: "web / workers web", label: "kai", status: "working", title: "web の作業"),
                 terminal("t9", where: "docs / workers docs", label: "pip", status: "working", title: "リード不在"),
                 terminal("t1", where: "app / lead", label: "wren", title: "リード"),
                 terminal("t7", where: "web / lead", label: "moss", title: "別のリード")], picked: "t1")
      w.peek_agent
      rows = w.picker_rows
      expect(rows.map { it.split("\t")[1] }).to eq %w[t1 t2 t7 t8 t9]
      expect(visible(rows[1]).index("fizz")).to eq visible(rows[0]).index("wren") + 2
    end
  end

  requirement "一覧で、peek-agent は、状態が変わってからの経過と、終わった端末が何をして終わったかを出す" do
    it "終わった端末には経過と最後のメッセージを出し、動いている端末は題を出す" do
      w = world([terminal("t1", where: "app / lead", label: "wren", title: "リード", msg: "テストを足した", status_ms: (Time.now.to_f - 300) * 1000),
                 terminal("t2", where: "app / workers app", label: "fizz", status: "working", title: "作業")], picked: "t1")
      w.peek_agent
      done, working = w.picker_rows
      expect(visible(done)).to include("5m").and end_with("テストを足した")
      expect(visible(working)).not_to match(/\d+[smhd]\b/)
      expect(visible(working)).to end_with("作業")
    end
  end

  requirement "一覧のプレビューで、peek-agent は、選んでいる端末の画面の終わりを、枠の行数だけ、名前と space の見出し付きで出す" do
    it "画面の最後の3行と名前 · space の見出しを返す" do
      w = world([terminal("t1", where: "app / lead", label: "wren", title: "リード")], screens: { "t1" => %w[行1 行2 行3 行4 行5] }, picked: "t1")
      w.peek_agent
      expect(w.picker_rows.first.split("\t")[2]).to eq "wren · app"
      expect(w.preview("t1")).to eq "行3\n行4\n行5\n"
    end
  end

  requirement "画面の終わりに入力欄があるとき、peek-agent は、入力欄から下を除いて出す" do
    it "罫線に挟まれた入力欄とその下の行を落とす" do
      screen = ["発言1", "最後の発言", "", "────────────────────", "❯ 次の指示", "────────────────────", "  ⏵⏵ auto mode", "[hc] only its screen"]
      w = world([terminal("t1", where: "app / lead", label: "wren")], screens: { "t1" => screen }, picked: "t1")
      w.peek_agent
      expect(w.preview("t1")).to eq "発言1\n最後の発言\n"
    end
  end

  requirement "入力欄が無いとき、peek-agent は、選択肢の ❯ の行を残し、終わりの空行だけ除く" do
    it "罫線の直後でない ❯ を消さず、末尾の空行だけ落とす" do
      w = world([terminal("t1", where: "app / lead", label: "wren")], screens: { "t1" => ["実行しますか", "❯ 1. はい", "  2. いいえ", "", ""] }, picked: "t1")
      w.peek_agent
      expect(w.preview("t1")).to eq "実行しますか\n❯ 1. はい\n  2. いいえ\n"
    end
  end

  requirement "名前か番号を渡すと、peek-agent は、一覧を出さずに、渡された claude の端末へ attach する" do
    it "札の名前・番号・hc の名前のどれでも見つける" do
      w = world([terminal("t1", where: "app / lead", label: "wren", title: "リード"),
                 terminal("t2", where: "app / workers app", label: "fizz", title: "作業"),
                 terminal("t5", where: "", name: "main-api"), terminal("t3", where: "app / 1", agent: "zsh")])
      %w[wren t2 main-api].each { expect(w.peek_agent(it).success?).to be true }
      expect(w.calls("fzf")).to be_empty
      expect(w.hc_calls("attach").map(&:last)).to eq %w[t1 t2 t5]
    end
  end

  requirement "claude の端末ではない名前や番号を渡すと、peek-agent は、見つからないと表示して失敗する" do
    it "シェルの番号を渡すと、終了コード1で断る" do
      w = world([terminal("t1", where: "app / lead", label: "wren"), terminal("t3", where: "app / 1", agent: "zsh")])
      result = w.peek_agent("t3")
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("no live terminal called t3")
      expect(w.hc_calls("attach")).to be_empty
    end
  end

  requirement "-o を付けると、peek-agent は、見るだけ（--observe）で attach する" do
    it "hc attach --observe を呼ぶ" do
      w = world([terminal("t1", where: "app / lead", label: "wren")])
      expect(w.peek_agent("-o", "wren").success?).to be true
      expect(w.hc_calls("attach")).to eq [%w[attach --observe t1]]
    end
  end

  requirement "-r を付けると、peek-agent は、端末の出力を読み取り専用の nvim で開く" do
    it "hc read の出力を nvim -R で開き、札は付けない" do
      w = world([terminal("t1", where: "app / lead", label: "wren")], screens: { "t1" => %w[line1 line2] })
      result = w.peek_agent("-r", "wren", env: { "HC_TERMINAL_ID" => "t9" })
      expect(result.exit_code).to eq(0), result.output
      expect(w.calls("nvim").first.first(2)).to eq ["-R", "+normal! G"]
      expect(result.stdout).to eq "line1\nline2\n"
      expect(w.hc_calls("label")).to be_empty
    end
  end

  requirement "attach している間だけ、peek-agent は、いまのペインの端末に映している番号の札 peek.origin を付ける" do
    it "attach の前に札を付け、終わったら外す" do
      w = world([terminal("t1", where: "app / lead", label: "wren")])
      expect(w.peek_agent("wren", env: { "HC_TERMINAL_ID" => "t9" }).exit_code).to eq 0
      expect(w.hc_calls("label")).to eq [%w[label t9 peek.origin=t1], %w[label t9 peek.origin=]]
    end
  end

  requirement "ペインが閉じられて落ちるとき、peek-agent は、いまのペインの端末の札 peek.origin を消す" do
    it "attach の最中に SIGHUP を受けると、札を消してから signal で終わる" do
      w = world([terminal("t1", where: "app / lead", label: "wren")], hc_then: 'Process.kill("HUP", Process.ppid) if ARGV.first == "attach"; sleep 0.5')
      result = w.peek_agent("wren", env: { "HC_TERMINAL_ID" => "t9" })
      expect(result.exit_code).to be_nil
      expect(w.hc_calls("label").last).to eq %w[label t9 peek.origin=]
    end
  end

  requirement "--help を付けると、peek-agent は、使い方を表示して成功で終わる" do
    it "--help と -h のどちらでも、使い方の一行を標準出力に出して終了する" do
      w = world([])
      %w[-h --help].each do |flag|
        result = w.peek_agent(flag)
        expect(result.exit_code).to eq 0
        expect(result.stdout).to include("usage: peek-agent [-r | -o] [<name or address>]")
      end
    end
  end

  requirement "知らない引数や組み合わせのとき、peek-agent は、使い方の1行を表示して失敗する" do
    it "知らない選択肢・両立しない選択肢・多すぎる名前を渡すと、使い方の1行を標準エラーに出す" do
      w = world([terminal("t1", where: "app / lead", label: "wren")])
      [["--x"], ["-r", "-o"], ["a", "b"]].each do |args|
        result = w.peek_agent(*args)
        expect(result.exit_code).to eq 1
        expect(result.stderr.chomp).to eq "peek-agent: usage: peek-agent [-r | -o] [<name or address>] (peek-agent --help)"
      end
    end
  end

  requirement "一覧で何も選ばずに閉じると、peek-agent は、何も映さずに失敗で終わる" do
    it "fzf を閉じると、attach せず終了コード1で終わる" do
      w = world([terminal("t1", where: "app / lead", label: "wren")], picked: nil)
      result = w.peek_agent
      expect(result.exit_code).to eq 1
      expect(result.output).to eq ""
      expect(w.hc_calls("attach")).to be_empty
    end
  end

  requirement "見られる端末が無いとき、peek-agent は、理由を表示して失敗する" do
    it "シェルしか無ければ、見る端末が無いと標準エラーに出して終わる" do
      w = world([terminal("t3", where: "app / 1", agent: "zsh")])
      result = w.peek_agent
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("peek-agent: no live terminal to look at")
    end
  end

  requirement "hc が失敗したとき、peek-agent は、失敗した hc の操作を表示して失敗する" do
    it "hc ls が失敗すると、hc の操作名を出して終わる" do
      w = world([terminal("t1", where: "app / lead", label: "wren")], hc_fails: true)
      result = w.peek_agent
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("peek-agent: hc ls failed")
    end
  end
end
