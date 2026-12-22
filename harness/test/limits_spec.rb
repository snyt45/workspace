require_relative "spec_helper"
require_relative "sandbox"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  SPEC = "RSpec.part do\n  requirement \"a は、x\" do\n    it(\"x\") { expect(1).to eq 1 }\n  end\n  requirement \"a は、y\" do\n    it(\"y\") { expect(1).to eq 1 }\n  end\nend\n"

  let(:parts_yml) do
    <<~YAML
      gate:
        mission: 使命
        limits:
          rules: 2
          spec_lines: 10
          code_lines: 4
          fakes: 1
    YAML
  end

  def build_repo(parts: parts_yml, commit_parts: true)
    sandbox.write("harness/test/limits", File.read(File.join(Sandbox::DOTFILES, "harness/test/limits")), executable: true)
    sandbox.write("harness/tools/gate/gate", "a\nb\nc\n")
    sandbox.write("harness/tools/gate/gate_spec.rb", SPEC)
    sandbox.write("harness/tools/gate/helper.rb", "FAKE_ONE = 1\n")
    sandbox.write("harness/tools/gate/spec.md", "# gate\n\n## 1つ目\n\n## 2つ目\n")
    sandbox.write("harness/tools/gate/starting_state.rb", "FAKE_ONE = 1\nfake_command(\"git\")\n")
    sandbox.write("harness/parts.yml", parts) if commit_parts
    sandbox.run(["git", "init", "-q"], chdir: sandbox.root)
    sandbox.run(["git", "add", "."], chdir: sandbox.root)
    sandbox.run(["git", "commit", "-q", "-m", "first"], chdir: sandbox.root, env: Sandbox::GIT_IDENTITY)
  end

  def limits(files: nil)
    sandbox.run([sandbox.path("harness/test/limits")], chdir: sandbox.root, env: { "GATE_FILES" => (files || []).join("\n") })
  end

  requirement "どの部品も上限の内なら、limits は、何も出さず成功で終わる" do
    it "終わる" do
      build_repo
      result = limits
      expect(result.exit_code).to eq(0), result.output
      expect(result.output).to eq ""
    end
  end

  requirement "上限を超える項目ごとに、limits は、部品・項目・今の値・上限を出して失敗で終わる" do
    it "規則・仕様の行・コードの行・偽物の数を数える" do
      build_repo(parts: parts_yml.sub("rules: 2", "rules: 1").sub("spec_lines: 10", "spec_lines: 4").sub("code_lines: 4", "code_lines: 3").sub("fakes: 1", "fakes: 0"))
      result = limits
      expect(result.exit_code).to eq 1
      expect(result.stderr.lines(chomp: true)).to eq ["gate rules: 2 (limit 1)", "gate spec_lines: 8 (limit 4)", "gate code_lines: 4 (limit 3)", "gate fakes: 1 (limit 0)"]
    end

    it "*_spec.rb の requirement も規則と仕様の行に数える" do
      build_repo(parts: parts_yml.sub("spec_lines: 10", "spec_lines: 100"))
      sandbox.write("harness/tools/gate/more_spec.rb", "RSpec.part do\n  requirement \"a は、z\" do\n    it(\"z\") { expect(1).to eq 1 }\n  end\nend\n")
      result = limits
      expect(result.stderr.lines(chomp: true)).to eq ["gate rules: 3 (limit 2)"]
    end
  end

  requirement "spec_lines が code_lines を超えると、limits は、spec_over_code の上限で止まる" do
    it "上限を超えたら、部品の名前と超えた行数と上限を出して失敗で終わる" do
      build_repo(parts: parts_yml.sub("fakes: 1", "fakes: 1\n    spec_over_code: 0"))
      result = limits
      expect(result.exit_code).to eq 1
      expect(result.stderr.lines(chomp: true)).to eq ["gate spec_over_code: 4 (limit 0)"]
    end

    it "上限の中でなら何も出さず成功で終わる" do
      build_repo(parts: parts_yml.sub("fakes: 1", "fakes: 1\n    spec_over_code: 4"))
      result = limits
      expect(result.exit_code).to eq 0
      expect(result.output).to eq ""
    end
  end

  requirement "表にある部品のフォルダが無い時、引数がある時、git のリポジトリの外では、limits は、理由を出して失敗で終わる" do
    it "終わる" do
      build_repo(parts: parts_yml + "ghost:\n  mission: 無い\n  limits:\n    rules: 1\n")
      expect(limits.stderr).to include("limits: no folder for part ghost")
      expect(sandbox.run([sandbox.path("harness/test/limits"), "x"], chdir: sandbox.root).stderr).to include("limits: usage: limits")
      outside = sandbox.run([sandbox.path("harness/test/limits")], chdir: "/")
      expect(outside.exit_code).to eq 1
      expect(outside.stderr).to include("limits: not in a git repository")
    end
  end

  requirement "HEAD を読めない時は、limits は、parts.yml が無いものとして通さず、理由を出して失敗で終わる" do
    it "終わる" do
      sandbox.write("harness/test/limits", File.read(File.join(Sandbox::DOTFILES, "harness/test/limits")), executable: true)
      sandbox.write("harness/parts.yml", parts_yml)
      sandbox.write("harness/tools/gate/gate", "a\n")
      sandbox.run(["git", "init", "-q"], chdir: sandbox.root)
      result = limits(files: ["harness/parts.yml", "x"])
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("limits: git ls-tree failed")
    end
  end

  requirement "使い方を聞かれたら、limits は、何をするかを出して成功で終わる" do
    it "終わる" do
      build_repo
      result = sandbox.run([sandbox.path("harness/test/limits"), "--help"], chdir: sandbox.root)
      expect(result.exit_code).to eq 0
      expect(result.stdout).to start_with("limits - ")
    end
  end

  requirement "limits は、spec.md と starting_state.rb を数えず、残りのファイルの偽物だけを数える" do
    it "数える" do
      build_repo
      expect(limits.output).to eq ""
      sandbox.write("harness/tools/gate/extra.rb", "FAKE_ONE = 1\n")
      result = limits
      expect(result.exit_code).to eq 1
      expect(result.stderr.lines(chomp: true)).to eq ["gate code_lines: 5 (limit 4)", "gate fakes: 2 (limit 1)"]
    end
  end

  requirement "harness/parts.yml をほかのファイルと一緒に変えると、limits は、失敗で終わる" do
    it "終わる" do
      build_repo
      result = limits(files: ["harness/parts.yml", "harness/tools/gate/gate"])
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("harness/parts.yml must be committed alone (also changed: harness/tools/gate/gate)")
    end

    it "parts.yml だけなら通り、GATE_FILES が無ければ見ない" do
      build_repo
      expect(limits(files: ["harness/parts.yml"]).exit_code).to eq 0
      expect(limits.exit_code).to eq 0
    end

    it "HEAD にまだ無い parts.yml は、ほかのファイルと一緒でよい" do
      build_repo(commit_parts: false)
      sandbox.write("harness/parts.yml", parts_yml)
      expect(limits(files: ["harness/parts.yml", "harness/tools/gate/gate"]).exit_code).to eq 0
    end
  end
end
