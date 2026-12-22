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

  requirement "review は、読めない基準を Invalid にし、原因の場所ごとに違う文を返す" do
    it "断る" do
      messages = ["criteria: [", "criteria: 1", "- 1", "criteria:\n- name: 1\n  items: []"].map do |yaml|
        Criteria.items(yaml)
        nil
      rescue Criteria::Invalid => e
        e.message
      end
      expect(messages.compact.size).to eq 4
      expect(messages.uniq.size).to eq 4
    end
  end
end
