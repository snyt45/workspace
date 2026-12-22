require "stringio"
require_relative "../../test/spec_helper"
require_relative "screen"
RSpec.part do
  let(:io) { StringIO.new }
  let(:screen) { Gate::Screen.new(io) }
  requirement "画面の行を出すとき、gate は、段の名前と秒数をそろえ、同じ行を記録に足す" do
    it "そろえる" do
      screen.row("checks", "✓ echo", 1.25)
      screen.row(nil, "next")
      expect(screen.text).to eq io.string
      expect(io.string.lines).to eq ["checks   #{'✓ echo'.ljust(Gate::Screen::TIME_COLUMN - 1)} 1.2s\n", "#{' ' * Gate::Screen::LABEL_WIDTH}next\n"]
    end
  end
  requirement "画面を終えるとき、gate は、空行のあと、まとめの文と秒数を出す" do
    it "出す" do
      screen.finish("✓ PASSED", 3.04)
      expect(io.string).to eq "\n#{'✓ PASSED'.ljust(Gate::Screen::TIME_COLUMN + Gate::Screen::LABEL_WIDTH)} 3.0s\n"
    end
  end
end
