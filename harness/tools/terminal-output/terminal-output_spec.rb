require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  TOOL = File.expand_path("check-terminal-output", __dir__)
  JA = "日本語"
  HINT = "Write terminal output in short English. Japanese stays for AI instructions, human documents, and app UI text."

  def check
    sandbox.run([TOOL], chdir: sandbox.root, env: { "GATE_FILES" => nil })
  end

  def commit(files)
    files.each { |path, text| sandbox.write(path, text) }
    sandbox.git(sandbox.root, "init", "-q")
    sandbox.git(sandbox.root, "add", ".")
    sandbox.git(sandbox.root, "commit", "-q", "-m", "first")
  end

  requirement "terminal-output は、出力の命令に日本語の文を渡す足した行を、ファイルと行を示して失敗する" do
    it "4つの言語の出力の命令と、変えたファイルの足した行を見る" do
      commit("app/base.rb" => "x = 1\n")
      lines = {
        "app/a.rb" => ["puts #{JA.inspect}", "warn(#{JA.inspect})", "print #{JA.inspect}", "abort #{JA.inspect}", "puts \"#{JA}: \#{count}\""],
        "app/b.sh" => ["echo #{JA.inspect}", "printf '%s\\n' #{JA.inspect}"],
        "app/c.py" => ["print(#{JA.inspect})", "sys.exit(#{JA.inspect})"],
        "app/d.ts" => ["console.log(#{JA.inspect})", "console.error(#{JA.inspect})", "console.log('http://#{JA}')"]
      }
      lines.each { |path, list| sandbox.write(path, list.join("\n") + "\n") }
      sandbox.write("app/base.rb", "x = 1\nputs #{JA.inspect}\n")
      sandbox.write("app/indent.rb", "  puts #{JA.inspect}\n")
      sandbox.write("bin/tool", "#!/usr/bin/env -S ruby -w\nputs #{JA.inspect}\n")
      sandbox.write("bin/tool.", "#!/opt/homebrew/bin/ruby -w\nputs #{JA.inspect}\n")

      result = check

      expect(result.exit_code).to eq 1
      expect(result.stdout).to eq ""
      expected = lines.flat_map { |path, list| list.each_with_index.map { |line, i| [path, i + 1, line] } }
      expected << ["app/base.rb", 2, "puts #{JA.inspect}"]
      expected << ["app/indent.rb", 1, "  puts #{JA.inspect}"]
      expected << ["bin/tool", 2, "puts #{JA.inspect}"]
      expected << ["bin/tool.", 2, "puts #{JA.inspect}"]
      expect(result.stderr.lines(chomp: true)).to eq expected.sort.map { |path, number, line| "#{path}:#{number}: #{line}" } + [HINT]
    end

    it "消したファイルと同じ文を新しいファイルに足しても、新しい行として止める" do
      commit("app/a.rb" => "puts #{JA.inspect}\n")
      File.delete(sandbox.path("app/a.rb"))
      sandbox.write("app/b.rb", "puts #{JA.inspect}\n")
      result = check
      expect(result.exit_code).to eq 1
      expect(result.stderr).to eq "app/b.rb:1: puts #{JA.inspect}\n#{HINT}\n"
    end
  end

  requirement "terminal-output は、日本語の出力の足した行を見つけたら、直し方を英語で伝える" do
    it "見つけた行の後に、短い英語と日本語のままでよい物を1行で伝える" do
      commit("app/base.rb" => "x = 1\n")
      sandbox.write("app/a.rb", "puts #{JA.inspect}\n")
      result = check
      expect(result.exit_code).to eq 1
      expect(result.stderr.lines(chomp: true)).to eq ["app/a.rb:1: puts #{JA.inspect}", HINT]
      expect(HINT).to include("short English", "AI instructions", "human documents", "app UI text")
    end
  end

  requirement "terminal-output は、今ある日本語の出力の行を変えない時は、何も出さずに成功する" do
    it "足した行・字下げだけの変更を通す" do
      commit("app/a.rb" => "puts #{JA.inspect}\nx = 1\n")
      sandbox.write("app/a.rb", "puts #{JA.inspect}\nx = 1\ny = 2\n")
      result = check
      expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "", ""]

      sandbox.git(sandbox.root, "add", ".")
      sandbox.git(sandbox.root, "commit", "-q", "-m", "add")
      sandbox.write("app/a.rb", "  puts #{JA.inspect}\nx = 1\ny = 2\n")
      result = check
      expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "", ""]
    end
  end

  requirement "terminal-output は、名前を変えたファイルの日本語の出力を、足した行と数える" do
    it "git mv したファイルを新しいファイルとして見る" do
      commit("app/a.rb" => "x = 1\nputs #{JA.inspect}\n")
      sandbox.git(sandbox.root, "mv", "app/a.rb", "app/b.rb")
      result = check
      expect(result.exit_code).to eq 1
      expect(result.stderr).to eq "app/b.rb:2: puts #{JA.inspect}\n#{HINT}\n"
    end
  end

  requirement "terminal-output は、日本語が変数・テスト・文書・見本だけにある時は、何も出さずに成功する" do
    it "出力の命令に渡さない日本語を見ない" do
      commit("app/base.rb" => "x = 1\n")
      sandbox.write("app/msg.rb", "MESSAGE = #{JA.inspect}\nputs MESSAGE\n")
      sandbox.write("app/prompt.rb", "PROMPT = <<~TEXT\n  #{JA}で答える\nTEXT\n")
      sandbox.write("spec/message_spec.rb", "it #{JA.inspect} do\n  expect(text).to eq(#{JA.inspect})\n  puts #{JA.inspect}\nend\n")
      sandbox.write("docs/note.md", "puts #{JA.inspect}\n")
      sandbox.write("samples/tool.sh", "echo #{JA.inspect}\n")
      sandbox.write("app/comment.rb", "# puts #{JA.inspect}\n")
      result = check
      expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "", ""]
    end
  end

  requirement "terminal-output は、別の行や heredoc の中身を追わず、同じ行の出力と日本語だけを見る" do
    it "heredoc の中身は通し、同じ行にあれば止める" do
      commit("app/base.rb" => "x = 1\n")
      sandbox.write("app/heredoc.rb", "puts <<~TEXT\n  #{JA}\nTEXT\n")
      sandbox.write("app/msg.rb", "message = #{JA.inspect}; puts message\n")
      result = check
      expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "", ""]

      sandbox.write("app/both.rb", "x = 1; puts #{JA.inspect}\n")
      result = check
      expect(result.exit_code).to eq 1
      expect(result.stderr).to eq "app/both.rb:1: x = 1; puts #{JA.inspect}\n#{HINT}\n"
    end
  end

  requirement "terminal-output は、ファイルの言語の出力の命令だけを見る" do
    it "Ruby に console.log や JavaScript に puts があっても止めない" do
      commit("app/base.rb" => "x = 1\n")
      sandbox.write("app/other.rb", "console.log(#{JA.inspect})\n")
      sandbox.write("app/other.js", "puts #{JA.inspect}\n")
      result = check
      expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "", ""]
    end
  end

  requirement "terminal-output は、harness の変更に gate check から当てられる" do
    it "gate は .gate の行を読み、日本語の出力の足した行で check-terminal-output を失敗させる" do
      commit("app/base.rb" => "x = 1\n")
      link = sandbox.path("harness/tools/terminal-output")
      FileUtils.mkdir_p(File.dirname(link))
      FileUtils.ln_s(File.expand_path(".", __dir__), link)
      line = File.readlines(File.join(Sandbox::DOTFILES, ".gate")).find { it.include?("terminal-output") }
      plan = "title: 題\npurpose: 目的\nscope:\n  - harness/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n"
      sandbox.write(".gate", line)
      sandbox.write("plan.yml", plan)
      sandbox.git(sandbox.root, "add", ".")
      sandbox.git(sandbox.root, "commit", "-q", "-m", "gate")
      state = { "plan" => { "file" => sandbox.path("plan.yml"), "text" => plan },
                "base" => sandbox.git(sandbox.root, "rev-parse", "HEAD"),
                "carried" => {}, "attempts" => [], "passed" => nil, "approved_comments" => [] }
      File.write(sandbox.path(".git/gate.json"), JSON.generate(state))
      sandbox.write("harness/bad.rb", "puts #{JA.inspect}\n")

      result = sandbox.run([File.join(Sandbox::DOTFILES, "harness/tools/gate/gate"), "check"], chdir: sandbox.root, env: { "GATE_FILES" => nil })

      expect(result.exit_code).not_to eq 0
      expect(result.stderr).to include("✗ harness/tools/terminal-output/check-terminal-output")
      expect(result.stderr).to include("    harness/bad.rb:1: puts #{JA.inspect}")
      expect(result.stderr).to include("    #{HINT}")
    end
  end

  requirement "terminal-output は、git が失敗した時は、理由を出して失敗する" do
    it "リポジトリの外では成功にしない" do
      folder = File.join(sandbox.root, "plain")
      FileUtils.mkdir_p(folder)
      result = sandbox.run([TOOL], chdir: folder, env: { "GATE_FILES" => nil, "GIT_DIR" => nil })
      expect(result.exit_code).to eq 1
      expect(result.stdout).to eq ""
      expect(result.stderr).to include("check-terminal-output: git status failed")
    end
  end
end
