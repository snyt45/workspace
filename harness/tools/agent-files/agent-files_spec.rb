require_relative "../../spec_helper"
require_relative "../../../test/support/agent_files_sandbox"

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

  requirement "履歴が200行を超えたら、agent-files は、古い行と、その写しを消す" do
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
