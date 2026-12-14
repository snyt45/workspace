require "minitest/autorun"
require_relative "../support/shape_check_sandbox"

describe "shapes.rb" do
  let(:sandbox) { ShapeCheckSandbox.new }
  after { sandbox.cleanup }

  describe "Ruby" do
    it "関数ごとに 名前・行・行数・入れ子の深さ・位置で並ぶ引数 を出す" do
      source = <<~RUBY
        class A
          def foo(a, b = 1, *rest, c:, d: 2, **options, &block)
            if a
              [1].each do |x|
                x
              end
            end
          end

          def self.bar = 1
        end
      RUBY

      assert_equal [%w[foo 2 7 2 2], %w[bar 10 1 0 0]], sandbox.shapes("a.rb", source)
    end

    it "elsif と後ろに付けた if は、入れ子を深くしない" do
      source = "def f(a)\n  if a\n    1\n  elsif a\n    2\n  end\n  return if a\nend\n"

      assert_equal [%w[f 1 8 1 1]], sandbox.shapes("a.rb", source)
    end

    it "拡張子の無いファイルは shebang で見分ける" do
      assert_equal [%w[f 2 1 0 0]], sandbox.shapes("tool", "#!/opt/homebrew/opt/ruby/bin/ruby\ndef f = 1\n")
      assert_equal [%w[f 2 1 0 0]], sandbox.shapes("tool2", "#!/usr/bin/env ruby\ndef f = 1\n")
    end
  end

  describe "TypeScript" do
    it "名前の無い関数は、代入した先の名前で呼ぶ" do
      source = <<~TS
        function f(a: number, b?: string, ...rest: string[]) {}
        const g = (x, y) => x
        const h = function (z) {}
        class C { m({ a, b }: P, c = 1) {} }
        run(() => 1)
      TS

      assert_equal [%w[f 1 1 0 2], %w[g 2 1 0 2], %w[h 3 1 0 1], %w[m 4 1 0 2], ["(anonymous)", "5", "1", "0", "0"]],
                   sandbox.shapes("a.ts", source)
    end

    it "else if は入れ子を深くせず、中の関数は外の関数の入れ子に数える" do
      source = "function f(a) {\n  if (a) {} else if (a) {} else {}\n  a.map(x => { if (x) {} })\n}\n"

      assert_equal [%w[f 1 4 2 1], ["(anonymous)", "3", "1", "1", "1"]], sandbox.shapes("a.tsx", source)
    end
  end

  describe "TSX" do
    it "JSX の行は行数から外し、ts では外さない" do
      source = "function C() {\n  const a = 1;\n  return (\n    <div>\n      <p />\n    </div>\n  );\n}\n"

      assert_equal [%w[C 1 5 0 0]], sandbox.shapes("a.tsx", source)
      assert_equal [%w[C 1 8 0 0]], sandbox.shapes("a.ts", source.sub("<div>", "div").sub("<p />", "p").sub("</div>", "d"))
    end
  end

  it "対応表に無い言語のファイルは出さない" do
    assert_empty sandbox.shapes("a.py", "def f(a, b, c, d):\n  pass\n")
  end
end
