require_relative "../../test/spec_helper"
require_relative "plan"

RSpec.part do
  full = [
    "# 名前が空の時に、登録を断る", "",
    "## 目的", "空の名前で登録できてしまう。登録の前に断る。", "",
    "## 範囲", "- app/models/user.rb", "- spec/models/*.rb", "",
    "## 仕様", "- 名前が空のユーザーを登録すると、User は、登録を断り、理由を返す", "- 名前がある今までの登録は、そのまま通る", "",
    "## 設計方針", "- 検証はモデルに置く", ""
  ].join("\n")

  requirement "題・目的・範囲・仕様・設計方針がそろった計画を読むと、題、範囲の glob の一覧、仕様の一覧、欄ごとの文を返す" do
    it "返す" do
      plan = Plan.read(full)
      expect(plan.title).to eq("名前が空の時に、登録を断る")
      expect(plan.scope).to eq(%w[app/models/user.rb spec/models/*.rb])
      expect(plan.spec.size).to eq(2)
      expect(plan.fields["目的"]).to eq("空の名前で登録できてしまう。登録の前に断る。")
      expect(plan.fields["設計方針"]).to eq("- 検証はモデルに置く")
      expect(plan).to be_valid
    end
  end

  requirement "欄が無いか中身が空の計画を読むと、足りない欄の名前を全部返す" do
    it "全部返す" do
      expect(Plan.read("# 題だけ\n\n## 目的\n\n## 範囲\n- a.rb\n").missing).to eq(%w[目的 仕様 設計方針])
      expect(Plan.read("").missing).to eq(%w[題 目的 範囲 仕様 設計方針])
    end
  end

  requirement "範囲か仕様が箇条書きでない計画を読むと、その欄を足りない欄として返す" do
    it "返す" do
      text = full.sub("- app/models/user.rb\n- spec/models/*.rb", "app/models/user.rb だけ").sub(/- 名前が空.*\n- 名前がある.*\n/, "文で書いた\n")
      expect(Plan.read(text).missing).to eq(%w[範囲 仕様])
    end
  end

  requirement "範囲の箇条書きに地の文の行が混ざる計画を読むと、範囲を足りない欄として返す" do
    it "返す" do
      expect(Plan.read(full.sub("- spec/models/*.rb", "- spec/models/*.rb\nただし例外あり")).missing).to eq(%w[範囲])
    end
  end
end
