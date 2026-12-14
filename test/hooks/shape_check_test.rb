require "minitest/autorun"
require_relative "../support/shape_check_sandbox"

describe "shape_check" do
  let(:sandbox) { ShapeCheckSandbox.new }
  after { sandbox.cleanup }

  def method_of(lines) = ShapeCheckSandbox.ruby_method("long", lines:)

  describe "差し戻すもの" do
    it "21 行の関数を書いた Write を差し戻し、関数の名前と行と数を示す" do
      out = sandbox.write_tool("a.rb", "x = 1\n#{method_of(21)}")

      assert_equal "block", out["decision"]
      assert out["reason"].start_with?("【hook shape_check】")
      assert_includes out["reason"], "- long（2 行目）: 行数 21（上限 20）"
      assert_includes out["reason"], "（hook shape_check の指摘で直す）"
      assert_equal "【hook shape_check】上限を超えた関数 1 個を差し戻した", out["systemMessage"]
    end

    it "位置で並ぶ引数 4 つと、入れ子の深さ 4 を差し戻す" do
      out = sandbox.write_tool("a.ts", "function f(a, b, c, d) {}\nfunction g(x) { if (x) { while (x) { for (;;) { try {} catch {} } } } }\n")

      assert_includes out["reason"], "- f（1 行目）: 位置で並ぶ引数 4（上限 3）"
      assert_includes out["reason"], "- g（2 行目）: 入れ子の深さ 4（上限 3）"
      assert_equal "【hook shape_check】上限を超えた関数 2 個を差し戻した", out["systemMessage"]
    end

    it "前から上限を超えていた関数を、さらに悪くした Edit を差し戻す" do
      on_disk = method_of(26)

      out = sandbox.edit("a.rb", on_disk:, old: "  x\n", new: "  x\n  x\n")

      assert_includes out["reason"], "行数 26（上限 20）"
    end
  end

  describe "逃げ道" do
    it "同じセッションの同じファイルの同じ関数の同じ物差しは、1回目だけ差し戻し、2回目は通す" do
      first = sandbox.write_tool("a.rb", method_of(21))

      assert_includes first["reason"], "同じ編集をもう一度する（2回目は通る）"
      assert_nil sandbox.write_tool("a.rb", method_of(21))
    end

    it "確かめ済みは、別の関数・別の物差し・別のファイル・別のセッションには効かない" do
      sandbox.write_tool("a.rb", method_of(21))

      assert_equal "block", sandbox.write_tool("a.rb", ShapeCheckSandbox.ruby_method("other", lines: 21))["decision"]
      assert_equal "block", sandbox.write_tool("a.rb", "def long(a, b, c, d) = 1\n")["decision"]
      assert_equal "block", sandbox.write_tool("b.rb", method_of(21))["decision"]
      assert_equal "block", sandbox.write_tool("a.rb", method_of(21), session_id: "s2")["decision"]
    end
  end

  describe "通すもの" do
    it "上限ちょうどの関数は通す" do
      assert_nil sandbox.write_tool("a.rb", "#{method_of(20)}def f(a, b, c) = [1].each { if a then while b do c end end }\n")
    end

    it "上限を超えた関数に触れない Edit と、短くした Edit は通す" do
      on_disk = "#{method_of(30)}def f = 2\n"

      assert_nil sandbox.edit("a.rb", on_disk:, old: "def f = 1", new: "def f = 2")
      assert_nil sandbox.write_tool("a.rb", method_of(25), original: method_of(30))
    end

    it "TSX は JSX の行を行数に数えず、ts の同じ行数は差し戻す" do
      body = "  return (\n    <div>\n#{"      <p />\n" * 30}    </div>\n  );\n"

      assert_nil sandbox.write_tool("a.tsx", "function C() {\n#{body}}\n")
      assert_equal "block", sandbox.write_tool("a.tsx", "function C() {\n#{"  x();\n" * 21}}\n")["decision"]
    end

    it "対応表に無い言語と文書のファイルは見ない" do
      assert_nil sandbox.write_tool("a.py", "def f(a, b, c, d):\n  pass\n")
      assert_nil sandbox.write_tool("a.md", method_of(40))
    end
  end

  it "--help で、何に反応し上限がいくつかを出す" do
    assert_includes sandbox.help_text, "PostToolUse"
    assert_includes sandbox.help_text, "行数 20"
  end
end
