require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  LINT = File.join(Sandbox::DOTFILES, "harness/skills/writing-rules/scripts/lint.rb")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def lint(text, type: nil, repo: nil)
    @run = sandbox.run_ruby(LINT, *(["--type", type] if type), *(["--repo", repo] if repo), sandbox.write("draft.md", text))
    @run.stdout.force_encoding("UTF-8").lines(chomp: true)
  end

  requirement "writing-rules は、コードと引用の外にある決まり文句とキーの記号に、場所を返す" do
    it "コードの囲み・行内コード・「」と行頭の > の中は見ない" do
      mark = "##"
      text = <<~MD
        結論から言うと、A を選ぶ。

        ```
        参考になれば幸いです
        puts "「"
        ```

        `いい質問ですね` と「ぜひ試してみてください」と「「はい」を選んで ⌘ を押す」。

        「これは
        参考になれば幸いです」

        > 「今後が期待されます

        #{mark} 重要なのは速さ

        ⌘ で開く。
      MD
      lines = lint(text)
      expect(lines.map { it[/:(\d+):/, 1] }).to eq %w[1 15 17]
      expect(lines.join("\n")).to include("結論から言うと", "重要なのは", "⌘")
    end
  end

  requirement "writing-rules は、リポジトリの場所を渡されると、開けないパスを見つからないパスとして返す" do
    it "あるパスは通し、無いパスだけを出し、場所を渡されなければ出さない" do
      sandbox.write("repo/app/exists.rb", "class Exists; end\n")
      text = "`app/exists.rb` と `app/exists.rb:12` と `app/missing.rb` と `args.repo` と `origin/main` と `application/json` と `Node.js` と `1.5` を見る。\n"
      lines = lint(text, repo: sandbox.path("repo"))
      expect(lines.size).to eq 1
      expect(lines.first).to include(":1:", "app/missing.rb")
      expect(lint(text)).to eq []
    end
  end

  requirement "writing-rules は、glob と < > の入った見本と URL を、開けないパスとして返さない" do
    it "開ける物が無くても指摘しない" do
      text = "`app/*.rb` と `app/**/*.rb` と `app/<name>.rb` と `https://example.com/app/x.rb` を見る。\n"
      expect(lint(text, repo: sandbox.folder("repo"))).to eq []
    end
  end

  requirement "writing-rules は、agenda と pr の型で、必須の見出しの抜けを返す" do
    it "足りない見出しを型の名前つきで出す" do
      expect(lint("## 背景\n\n本文\n", type: "agenda").join).to include("型 agenda の見出し「問題」が無い")
      expect(lint("## 背景\n", type: "pr").join).to include("型 pr の見出し「やったこと」が無い")
    end
  end
end
