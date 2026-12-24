require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  let(:world) { Sandbox.new }
  after { world.cleanup }

  def folder = world.folder("repo")
  def home = world.folder("home")

  def run_hook(command, cwd: folder, env: { "HOME" => home })
    input = { tool_name: "Bash", tool_input: { command: }, cwd: }.to_json
    world.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "report-files", input:, env:)
  end

  def send_command(message) = %(hc send t1 '#{message}')

  def stopped(result) = result.exit_code == 2

  requirement "作業者が hc send で送る文の1行目に「完了」があり、文の中に無い文書のパスがあると、report-files は、送る前に止め、無いパスを示す" do
    it "止めて、無いパスを出す" do
      missing = world.path("report/missing.md")
      result = run_hook(send_command("完了: 結果は #{missing}"))
      expect(stopped(result)).to be true
      expect(result.stderr).to include(missing)
      expect(result.stderr).to include("Write them before sending again")
      expect(result.stdout).to eq ""
    end
  end

  requirement "止めた時、report-files は、書けていなければ書いてから送ることと、無いのが正しいパスは <> で囲めば送れることを示す" do
    it "書き直しと <> の逃げ道を示す" do
      missing = world.path("report/a.md")
      result = run_hook(send_command("完了: #{missing}"))
      expect(result.stderr).to include("Write them before sending again", "wrap it in <>")
    end
  end

  requirement "送る文のパスが全部ある場合、report-files は、止めない" do
    it "通す" do
      first = world.write("report/one.md", "one")
      second = world.write("report/two.html", "two")
      result = run_hook(send_command("完了: #{first} と #{second}"))
      expect([result.exit_code, result.stderr]).to eq [0, ""]
    end
  end

  requirement "1行目に「完了」が無い文と、hc send でないコマンドを、report-files は、止めない" do
    it "通す" do
      missing = world.path("report/missing.md")
      expect(run_hook(send_command("相談: #{missing}")).exit_code).to eq 0
      expect(run_hook(send_command("途中です。\n完了: #{missing}")).exit_code).to eq 0
      expect(run_hook(%(echo 'hc send t1 完了: #{missing}')).exit_code).to eq 0
      expect(run_hook(%(ls #{missing})).exit_code).to eq 0
    end
  end

  requirement "report-files は、/ か ~/ か docs/plans/ で始まり、.md か .html で終わる文書のパスだけを見る" do
    it "文書のパスだけを見る" do
      missing_md = world.path("report/missing.md")
      missing_html = world.path("report/missing.html")
      expect(stopped(run_hook(send_command("完了: #{missing_md}")))).to be true
      expect(stopped(run_hook(send_command("完了: #{missing_html}")))).to be true
      ["report/missing.rb", "report/missing.ts", "report/missing.png", "report/missing.yml"].each do |file|
        expect(run_hook(send_command("完了: #{world.path(file)}")).exit_code).to eq 0
      end
      expect(run_hook(send_command("完了: other/missing.md")).exit_code).to eq 0
      expect(stopped(run_hook(send_command("完了: docs/plans/missing.md")))).to be true
      expect(stopped(run_hook(send_command("完了: ~/missing.md")))).to be true
    end
  end

  requirement "report-files は、日本語や : の直後と日本語のファイル名のパスも見る" do
    it "日本語の文の中のパスも見る" do
      missing = world.path("report/missing.md")
      japanese = world.path("report/結果.md")
      japanese_existing = world.write("report/結果あり.md", "ok")
      [
        "完了: 結果は#{missing}",
        "完了: #{missing}を書いた",
        "完了:#{missing}",
        "完了: **#{missing}**"
      ].each do |message|
        result = run_hook(send_command(message))
        expect([message, stopped(result), result.stderr.include?(missing)]).to eq [message, true, true]
      end
      expect(stopped(run_hook(send_command("完了: #{japanese}")))).to be true
      expect(run_hook(send_command("完了: #{japanese_existing}")).exit_code).to eq 0
      expect(stopped(run_hook(send_command("完了: docs/plans/a/結果.md")))).to be true
    end
  end

  requirement "report-files は、相対パス・URL・伏せ字の一部を絶対パスとして見ない" do
    it "語の途中や URL を見ない" do
      [
        "完了: docs/資料/a.md を直した",
        "完了: 資料/a.md を直した",
        "完了: 設計/メモ/a.md を直した",
        "完了: **/docs/a.md を直した",
        "完了: https://example.com/wiki/日本/a.md",
        "完了: harness/**/README.md",
        "完了: …/report/a.md",
        "完了: src/**/README.md",
        "完了: foo/bar.md"
      ].each do |message|
        result = run_hook(send_command(message))
        expect([message, result.exit_code]).to eq [message, 0]
      end
    end
  end

  requirement "docs/plans/ で始まるパスが作業中のフォルダに無く main の作業場所にある場合、report-files は、あるものとして扱う" do
    it "main や worktree の文書を通す" do
      main = world.git_repository("main-repo")
      world.write("main-repo/docs/plans/exists.md", "plan")
      world.write("main-repo/README.md", "readme")
      world.git(main, "add", ".")
      world.git(main, "commit", "-q", "-m", "plan")
      worktree = world.path("worktree")
      world.git(main, "worktree", "add", "-q", "-b", "feature", worktree)
      expect(run_hook(send_command("完了: docs/plans/exists.md"), cwd: world.path("worktree")).exit_code).to eq 0
      world.write("worktree/docs/plans/local.md", "local")
      expect(run_hook(send_command("完了: docs/plans/local.md"), cwd: world.path("worktree")).exit_code).to eq 0
      world.write("worktree/harness/a.txt", "a")
      nested = run_hook(send_command("完了: docs/plans/local.md"), cwd: world.path("worktree/harness"))
      expect([nested.exit_code, nested.stderr]).to eq [0, ""]
      result = run_hook(send_command("完了: docs/plans/missing.md"), cwd: world.path("worktree"))
      expect(stopped(result)).to be true
      expect(result.stderr).to include("docs/plans/missing.md")
    end
  end

  requirement "report-files は、<>*{}…$ か ... のどれかを含むパスを見ない" do
    it "伏せ字や省略のあるパスを通す" do
      paths = ["/Users/x/<name>.md", "/Users/x/*.md", "/Users/x/{a,b}.md", "/Users/x/…/a.md", "/Users/x/$DIR/a.md", "docs/plans/.../a.md"]
      paths.each do |path|
        result = run_hook(send_command("完了: #{path}"))
        expect([path, result.exit_code]).to eq [path, 0]
      end
    end
  end

  requirement "report-files は、パスの終わりの :行番号 と句読点・括弧・引用符をパスに含めない" do
    it "後ろの印を外して見る" do
      existing = world.write("report/exists.md", "ok")
      missing = world.path("report/missing.md")
      variants = [
        %(完了: #{existing}:12),
        %(完了: 「#{existing}」。),
        %(完了: （#{existing}）),
        %("完了: #{existing}")
      ]
      variants.each do |message|
        expect([message, run_hook(send_command(message)).exit_code]).to eq [message, 0]
      end
      result = run_hook(send_command("完了: #{missing}:12。"))
      expect(stopped(result)).to be true
      expect(result.stderr).to include(missing)
      expect(result.stderr).not_to include("#{missing}:12")
      ["完了: #{missing}.", "完了: #{missing}．", "完了: #{missing}.。"].each do |message|
        punctuated = run_hook(send_command(message))
        expect([message, stopped(punctuated), punctuated.stderr.include?(missing)]).to eq [message, true, true]
      end
    end
  end

  requirement "report-files は、heredoc を $(cat <<'EOF' …) で渡す hc send の文も読み、読めない形は止めない" do
    it "heredoc を読み、読めない形は通す" do
      missing = world.path("report/missing.md")
      command = %(hc send t1 "$(cat <<'EOF'\n完了: it's #{missing}\nEOF\n)")
      result = run_hook(command)
      expect(stopped(result)).to be true
      expect(result.stderr).to include(missing)

      readable = %(msg='完了: #{missing}'\nhc send t1 "$msg")
      expect(run_hook(readable).exit_code).to eq 0
      expect(run_hook(%(hc send t1 'unterminated)).exit_code).to eq 0
    end
  end

  requirement "report-files は、env などを前につけた hc send も送る文を読む" do
    it "前置き語の後ろの hc send を読む" do
      missing = world.path("report/missing.md")
      ["/usr/bin/env A=1 hc send t1 '完了: #{missing}'", "command hc send t1 '完了: #{missing}'",
       "env -i hc send t1 '完了: #{missing}'"].each do |command|
        result = run_hook(command)
        expect([command, stopped(result), result.stderr.include?(missing)]).to eq [command, true, true]
      end
    end
  end
end
