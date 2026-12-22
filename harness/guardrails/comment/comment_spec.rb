require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  let(:world) { Sandbox.new }
  after { world.cleanup }

  def hook(tool_name, file, tool_input, session: "s1", original: nil)
    input = { session_id: session, tool_name:, tool_input: tool_input.merge("file_path" => world.path(file)) }
    input[:tool_response] = original ? { "originalFile" => original } : {}
    world.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "comment",
                   input: input.to_json, env: { "TMPDIR" => world.root })
  end

  def edit(file, before, after, **options)
    hook("Edit", file, { "old_string" => before, "new_string" => after }, **options)
  end

  def write_file(file, content, original: nil, **options)
    hook("Write", file, { "content" => content }, original:, **options)
  end

  def verdict(result)
    return :block if result.success? && result.stderr.empty? && result.json&.dig("decision") == "block"
    return :pass if result.success? && result.output.empty?
    raise "broken: exit #{result.exit_code}: #{result.output}"
  end

  def reason(result) = result.json.fetch("reason")

  def question(label) = Comment::Findings::LABELS.find { it.name == label }.question

  requirement "コメントを足すと、comment は、足した行と直す指示を返して差し戻す" do
    it "差し戻す" do
      result = edit("a.py", "x = 1", "# 回避策\nx = 1")
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include("- # 回避策", Comment::Findings::BANNED_ADVICE, Comment::Cli::FIX_FIRST)
    end
  end

  requirement "「理由: 」か「例: 」で始まるコメントは、comment は、同じ場所なら1回目だけ問いを付けて差し戻す" do
    it "1回目だけ差し戻す" do
      first = edit("b.ts", "", "// 理由: A\n// 例: B")
      expect(verdict(first)).to eq :block
      expect(reason(first)).to include("- // 理由: A", "- // 例: B", question("理由"), question("例"))
      expect(verdict(edit("b.ts", "", "// 理由: A\n// 例: B"))).to eq :pass
      expect(verdict(edit("b.ts", "", "// 理由: C"))).to eq :block
      expect(verdict(edit("c.py", "", "# 理由: A"))).to eq :block
      expect(verdict(edit("b.ts", "", "// 理由: A\n// 例: B", session: "s2"))).to eq :block
    end
  end

  requirement "普通のコメントとラベルのコメントを一緒に足すと、comment は、1つの返事にまとめて差し戻す" do
    it "まとめる" do
      result = edit("d.py", "", "# 説明\n# 理由: A")
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include("- # 説明", "- # 理由: A", question("理由"), Comment::Cli::FIX_FIRST)
    end
  end

  requirement "拡張子の無いファイルでも、comment は、shebang の言語でコメントを見分けて差し戻す" do
    it "差し戻す" do
      written = write_file("wt", "#!/bin/sh\n# 説明\n")
      world.write("wt", "#!/usr/bin/env zsh\n")
      edited = edit("wt", "", "# 説明")
      expect([verdict(written), verdict(edited)]).to eq [:block, :block]
    end
  end

  requirement "Write で前からあるコメントを残して足しても、comment は、新しく足した行だけ差し戻す" do
    it "差し戻す" do
      result = write_file("a.py", "# existing\n# added\n", original: "# existing\n")
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include("- # added")
      expect(reason(result)).not_to include("existing")
    end
  end

  requirement "コメントが増えない書き換えなら、comment は、通す" do
    it "通す" do
      expect(verdict(edit("a.py", "# 説明\nx = 1", "if y:\n    # 説明\n    url = 'http://example.com'\n"))).to eq :pass
    end
  end

  requirement "shebang や道具への指示のコメントなら、comment は、通す" do
    it "通す" do
      expect(verdict(edit("a.sh", "", "#!/bin/sh\n# shellcheck disable=SC2086\n"))).to eq :pass
    end
  end

  requirement "Ruby の補間の行は、comment は、コメントとして見ずに通す" do
    it "通す" do
      expect(verdict(edit("a.rb", "", "text = <<~T\n\#{name}さん\nT\n"))).to eq :pass
    end
  end

  requirement "文書や設定のファイルなら、comment は、中身を見ずに通す" do
    it "通す" do
      expect(verdict(write_file("a.md", "# 見出し\n"))).to eq :pass
      expect(verdict(write_file("Brewfile", "# 見出し\n"))).to eq :pass
    end
  end
end
