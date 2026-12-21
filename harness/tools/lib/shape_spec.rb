require_relative "../../test/spec_helper"
require_relative "yaml_file"
require_relative "ask_ai"

RSpec.part do
  schema = Shape.record(name: Shape::FILLED_TEXT, tags: Shape.filled_list(Shape::FILLED_TEXT), count: Shape::WHOLE)

  requirement "形に合う値は問題なしで、合わない所は、最上位のキーから始まる道筋で返す" do
    it "返す" do
      expect(Shape.problems({ "name" => "a", "tags" => ["x"], "count" => 1 }, schema)).to eq([])
      expect(Shape.problems({ "name" => " ", "tags" => ["x", ""], "count" => "1" }, schema)).to eq([["name"], ["tags", 1], ["count"]])
      expect(Shape.problems({ "name" => "a", "tags" => [] }, schema)).to contain_exactly(["tags"], ["count"])
    end
  end

  requirement "真偽の値は true か false だけが合う" do
    it "合う" do
      expect(Shape.problems(true, Shape::YES_NO)).to eq([])
      expect(Shape.problems(false, Shape::YES_NO)).to eq([])
      expect(Shape.problems("true", Shape::YES_NO)).to eq([[]])
    end
  end

  requirement "合わない最上位のキーの名前を、形の定義の並びで返す" do
    it "返す" do
      expect(Shape.failing_keys({ "name" => "a", "tags" => [], "count" => "x" }, schema)).to eq(%w[tags count])
    end
  end

  requirement "YAML を読むと、中身と問題を返し、YAML として読めない物や安全でない物は、中身なしで yaml の問題にする" do
    it "返す" do
      expect(YamlFile.read("name: a\ntags: [x]\ncount: 1\n", schema).valid?).to be(true)
      expect(YamlFile.read("name: [", schema).problems).to eq([["yaml"]])
      expect(YamlFile.read("name: !ruby/object:Object {}\n", schema).data).to be_nil
      expect(YamlFile.describe(["criteria", 0, "name"])).to eq("criteria[0].name")
    end
  end

  requirement "AI の答えの形は、同じ Shape で書いた物と同じになる" do
    it "同じ" do
      expect(AskAi.list_of(:findings, text: AskAi::TEXT)).to eq(Shape.list_of(:findings, text: Shape::TEXT))
    end
  end
end
