require_relative "../../test/spec_helper"
require_relative "agent_files_sandbox"

RSpec.part do
  let(:sandbox) { AgentFilesSandbox.new }
  after { sandbox.cleanup }

  let(:state) { sandbox.folder("state") }

  def agent_files(*args, fzf_picks: nil, in_a_herdr_pane: false)
    sandbox.fake_command("fzf", reads_input: true, picks: fzf_picks)
    sandbox.fake_command("nvim")
    env = { "XDG_STATE_HOME" => state, "HC_TERMINAL_ID" => in_a_herdr_pane ? "T-own" : nil, "COLUMNS" => "120" }
    sandbox.run([AgentFilesSandbox::AGENT_FILES, *args], env:, chdir: sandbox.work_dir)
  end

  def history = File.readlines(File.join(state, "reads.tsv"), chomp: true).map { it.split("\t") }

  requirement "履歴が200行を超えたら、agent-files は、古い行と、古い行の写しを消す" do
    it "201行目を足すと、いちばん古い行と、その写しが消える" do
      plan = sandbox.write("work/plan-b.txt", "# 案B\n")
      first_copy = sandbox.write("state/reads/old.md", "# 古い\n")
      lines = ["2026-12-01 00:00\t-\t最初\t#{first_copy}\t/tmp/old.md\n"] + (1..199).map { "2026-12-01 00:00\t-\t埋め#{it}\t#{plan}#{it}\n" }
      File.write(File.join(state, "reads.tsv"), lines.join)

      agent_files("add", "plan-b.txt", "最後")

      expect(history.size).to eq 200
      expect(history.last[2]).to eq "最後"
      expect(File.exist?(first_copy)).to be false
    end
  end

  requirement "別々のファイルを同時に足しても、agent-files は、行も写しも1つも失わない" do
    CONCURRENT_FILES = 10

    def add_at_once(verb)
      files = (1..CONCURRENT_FILES).map { sandbox.write("work/n#{it}.#{it.odd? ? 'md' : 'txt'}", "# 題#{it}\n本文\n") }
      env = { "XDG_STATE_HOME" => state, "HC_TERMINAL_ID" => nil }
      runs = files.each_with_index.map do |file, index|
        Thread.new do
          if verb == "add"
            sandbox.run([AgentFilesSandbox::AGENT_FILES, "add", file, "題#{index + 1}"], env:, chdir: sandbox.work_dir)
          else
            sandbox.run([AgentFilesSandbox::AGENT_FILES, "from-reply"], env:, chdir: sandbox.work_dir, input: JSON.generate("last_assistant_message" => file))
          end
        end
      end.map(&:value)
      [files, runs]
    end

    def expect_nothing_lost(files, runs)
      expect(runs.map(&:exit_code)).to all(eq 0)
      expect(history.map { it[4] }).to match_array(files)
      expect(history.map { it[3] }).to all(satisfy { File.file?(it) })
      expect(Dir.children(File.join(state, "reads"))).to match_array(history.map { File.basename(it[3]) }.select { |name| name.end_with?("-n1.html", "-n3.html", "-n5.html", "-n7.html", "-n9.html") })
      expect(Dir.children(state).grep(/\.tmp\z/)).to be_empty
    end

    it "10個を add で同時に足すと、10行と、Markdown の5つの写しが全部残る" do
      expect_nothing_lost(*add_at_once("add"))
    end

    it "10個を from-reply で同時に足すと、10行と、Markdown の5つの写しが全部残る" do
      expect_nothing_lost(*add_at_once("from-reply"))
    end
  end

  requirement "返事のファイルを足すのに失敗しても、agent-files は、from-reply で、残りを足し、失敗を標準エラーに1行出す" do
    it "読めないファイルの後ろのファイルは足され、標準エラーは1行になる" do
      bad = sandbox.write("work/bad.md", "# 題\n")
      File.chmod(0o000, bad)
      good = sandbox.write("work/plan-b.txt", "# 案B\n")
      env = { "XDG_STATE_HOME" => state, "HC_TERMINAL_ID" => nil }
      result = sandbox.run([AgentFilesSandbox::AGENT_FILES, "from-reply"], env:, chdir: sandbox.work_dir, input: JSON.generate("last_assistant_message" => "#{bad}\n#{good}"))

      expect(result.exit_code).to eq 0
      expect(result.stdout).to eq ""
      expect(result.stderr.lines.size).to eq 1
      expect(history.map { it[4] }).to eq [good]
    end
  end

  requirement "履歴を書き換えるとき、agent-files は、書きかけの履歴を残さず、リンクと権限を保つ" do
    it "履歴がリンクなら、リンク先を置き換えて、リンクを残し、権限を変えない" do
      real = sandbox.write("elsewhere/reads.tsv", "")
      File.chmod(0o600, real)
      FileUtils.mkdir_p(state)
      File.symlink(real, File.join(state, "reads.tsv"))

      agent_files("add", sandbox.write("work/plan-b.txt", "# 案B\n"), "案B")

      expect(File.symlink?(File.join(state, "reads.tsv"))).to be true
      expect(File.read(real)).to include("案B")
      expect(File.stat(real).mode & 0o777).to eq 0o600
      expect(Dir.children(File.dirname(real)).grep(/\.tmp\z/)).to be_empty
    end
  end

  requirement "一覧で、agent-files は、ファイルの種類ごとに色を変える" do
    it "画像は緑、HTML は黄で、種類の字を塗る" do
      agent_files("add", sandbox.write("work/shot.png", "png"), "画像")
      agent_files("add", sandbox.write("work/page.html", "<p>x</p>"), "ページ")

      agent_files

      menu = sandbox.fzf_input.lines(chomp: true)
      expect(menu.find { it.include?("画像") }).to match(/\e\[32mpng /)
      expect(menu.find { it.include?("ページ") }).to match(/\e\[33mhtml/)
    end
  end

  requirement "herdr-app の中では、agent-files は、preview.lua が描ける拡張子をすべてプレビューに回す" do
    it "nvim の preview.lua の KINDS に並ぶ拡張子（Markdown は HTML に描くので除く）を選ぶと、画面の無い nvim を呼ぶ" do
      preview_lua = File.read(File.join(Sandbox::DOTFILES, "nvim/.config/nvim/lua/features/preview.lua"))
      kinds = preview_lua[/local KINDS = \{(.*?)\}/m, 1].scan(/(\w+) = true/).flatten
      expect(kinds).not_to be_empty

      previewed = kinds - %w[md markdown]
      previewed.each do |kind|
        sandbox.write("work/x.#{kind}", "x")
        agent_files("add", "x.#{kind}", "x.#{kind}")
        agent_files(fzf_picks: "x.#{kind}", in_a_herdr_pane: true)
      end

      expect(sandbox.calls("nvim").count { it.first == "--headless" }).to eq previewed.size
    end
  end
end
