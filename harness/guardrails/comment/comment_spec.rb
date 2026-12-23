require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  let(:world) { Sandbox.new }
  after { world.cleanup }

  def hook(tool_name, file, tool_input, original: nil)
    input = { tool_name:, tool_input: tool_input.merge("file_path" => world.path(file)) }
    input[:tool_response] = original ? { "originalFile" => original } : {}
    world.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "comment", input: input.to_json)
  end

  def edit(file, before, after)
    hook("Edit", file, { "old_string" => before, "new_string" => after })
  end

  def write_file(file, content, original: nil)
    hook("Write", file, { "content" => content }, original:)
  end

  def verdict(result)
    return :pass if result.success? && result.output.empty?
    return :notice if result.success? && result.stderr.empty? && !result.json.key?("decision") && context(result)
    raise "broken: exit #{result.exit_code}: #{result.output}"
  end

  def context(result) = result.json.dig("hookSpecificOutput", "additionalContext")

  requirement "コメントを足すと、comment は、止めずに、足した行と基本は消すことを知らせる" do
    it "知らせる" do
      result = edit("a.py", "x = 1", "# 回避策\nx = 1")
      expect(verdict(result)).to eq :notice
      expect(context(result)).to include("- # 回避策", Comment::Cli::ADVICE)
    end
  end

  requirement "「理由: 」か「例: 」で始まるコメントでも、comment は、ほかのコメントと同じに毎回知らせる" do
    it "知らせる" do
      results = Array.new(2) { edit("b.ts", "", "// 理由: A\n// 例: B") }
      expect(results.map { verdict(it) }).to eq [:notice, :notice]
      expect(context(results.last)).to include("- // 理由: A", "- // 例: B")
    end
  end

  requirement "拡張子の無いファイルでも、comment は、shebang の言語でコメントを見分けて知らせる" do
    it "知らせる" do
      written = write_file("wt", "#!/bin/sh\n# 説明\n")
      world.write("wt", "#!/usr/bin/env zsh\n")
      edited = edit("wt", "", "# 説明")
      expect([verdict(written), verdict(edited)]).to eq [:notice, :notice]
    end
  end

  requirement "Write で前からあるコメントを残して足しても、comment は、新しく足した行だけ知らせる" do
    it "知らせる" do
      result = write_file("a.py", "# existing\n# added\n", original: "# existing\n")
      expect(verdict(result)).to eq :notice
      expect(context(result)).to include("- # added")
      expect(context(result)).not_to include("existing")
    end
  end

  requirement "コメントが増えない書き換えなら、comment は、何も出さない" do
    it "出さない" do
      expect(verdict(edit("a.py", "# 説明\nx = 1", "if y:\n    # 説明\n    url = 'http://example.com'\n"))).to eq :pass
    end
  end

  requirement "annotate が書くテーブルの一覧なら、comment は、何も出さない" do
    it "出さない" do
      schema = "# == Schema Information\n#\n# Table name: users\n#\n#  id  :bigint  not null\n#\n"
      written = write_file("user.rb", "#{schema}class User\nend\n")
      world.write("user.rb", "#{schema.sub("#  id", "#  period  :int4range\n#  id")}class User\nend\n")
      edited = edit("user.rb", "#  id  :bigint  not null", "#  period  :int4range\n#  id  :bigint  not null")
      expect([verdict(written), verdict(edited)]).to eq [:pass, :pass]
    end
  end

  requirement "shebang や道具への指示のコメントなら、comment は、何も出さない" do
    it "出さない" do
      expect(verdict(edit("a.sh", "", "#!/bin/sh\n# shellcheck disable=SC2086\n"))).to eq :pass
    end
  end

  requirement "Ruby の補間の行は、comment は、コメントとして見ずに何も出さない" do
    it "出さない" do
      expect(verdict(edit("a.rb", "", "text = <<~T\n\#{name}さん\nT\n"))).to eq :pass
    end
  end

  requirement "文書や設定のファイルなら、comment は、中身を見ずに何も出さない" do
    it "出さない" do
      expect(verdict(write_file("a.md", "# 見出し\n"))).to eq :pass
      expect(verdict(write_file("Brewfile", "# 見出し\n"))).to eq :pass
    end
  end
end
