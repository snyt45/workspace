require "yaml"
require_relative "../../test/spec_helper"
require_relative "criteria"

RSpec.part do
  text = <<~YAML
    criteria:
      - name: 価値がある
        items:
          - { role: 初見レビュー, text: 目的を満たす }
          - { role: 機械, text: テストが通る }
      - name: 信用できる
        items:
          - { role: 機械, text: doctor が通る }
  YAML

  requirement "roles を渡さなければ、review は、項目が空の基準も含めて全部を返し、渡せば、役の項目だけにして空の基準を落とす" do
    it "返す" do
      expect(Criteria.items(text)).to eq([["価値がある", %w[目的を満たす テストが通る]], ["信用できる", ["doctor が通る"]]])
      expect(Criteria.items(text, roles: ["初見レビュー"])).to eq([["価値がある", ["目的を満たす"]]])
    end
  end

  requirement "review は、owned_by で、役の項目の文を、基準をまたいで並べて返す" do
    it "返す" do
      expect(Criteria.owned_by(text, "機械")).to eq(["テストが通る", "doctor が通る"])
    end
  end

  requirement "読めない基準を、review は、Invalid にし、YAML として読めない時と形の違う時で文を分ける" do
    it "断る" do
      expect { Criteria.items("criteria: [") }.to raise_error(Criteria::Invalid, "cannot read the criteria file: not valid YAML")
      expect { Criteria.items("criteria: 1") }.to raise_error(Criteria::Invalid, "cannot read the criteria file: wrong shape at criteria")
      expect { Criteria.items("- 1") }.to raise_error(Criteria::Invalid, "cannot read the criteria file: wrong shape at the top level")
    end
  end

  requirement "review は、実物の受け入れ基準のトップレベルのキーが criteria だけであることを確かめる" do
    it "確かめる" do
      text = File.read(File.expand_path("../../acceptance-criteria.yml", __dir__))
      expect(YAML.safe_load(text).keys).to eq(["criteria"])
    end
  end
end
