require_relative "../../test/spec_helper"
require_relative "plan"

RSpec.part do
  full = <<~YAML
    title: 名前が空の時に、登録を断る
    purpose: 空の名前で登録できてしまう。登録の前に断る。
    scope:
      - app/models/user.rb
      - spec/models/*.rb
    spec:
      - 名前が空のユーザーを登録すると、User は、登録を断り、理由を返す
      - 名前がある今までの登録は、そのまま通る
    design:
      - 検証はモデルに置く
  YAML

  requirement "title・purpose・scope・spec・design がそろった計画を、plan は、題、目的、範囲の glob、仕様、設計方針に分けて返す" do
    it "返す" do
      plan = Plan.read(full)
      expect(plan.title).to eq("名前が空の時に、登録を断る")
      expect(plan.purpose).to eq("空の名前で登録できてしまう。登録の前に断る。")
      expect(plan.scope).to eq(%w[app/models/user.rb spec/models/*.rb])
      expect(plan.spec.size).to eq(2)
      expect(plan.design).to eq(["検証はモデルに置く"])
      expect(plan).to be_valid
    end
  end

  requirement "キーが無いか、中身が空の計画から、plan は、足りないキーの名前を全部返す" do
    it "全部返す" do
      expect(Plan.read("title: 題だけ\npurpose: ''\nscope: [a.rb]\n").missing).to eq(%w[purpose spec design])
      expect(Plan.read("{}").missing).to eq(%w[title purpose scope spec design])
    end
  end

  requirement "scope・spec・design が配列でないか空の配列の計画を、plan は、形の違うキーとして返す" do
    it "返す" do
      text = full.sub(/scope:\n(  - .*\n)+/, "scope: app/models/user.rb\n").sub(/spec:\n(  - .*\n)+/, "spec: []\n")
      expect(Plan.read(text).missing).to eq(%w[scope spec])
    end
  end

  requirement "配列の中に文字列でない物か空の文字列がある計画を、plan は、形の違うキーとして返す" do
    it "返す" do
      expect(Plan.read(full.sub("  - 検証はモデルに置く", "  - 3")).missing).to eq(%w[design])
      expect(Plan.read(full.sub("  - app/models/user.rb", "  - ''")).missing).to eq(%w[scope])
    end
  end

  requirement "YAML として読めない計画か、キーの集まりでない計画を、plan は、yaml を足りないキーとして返す" do
    it "返す" do
      expect(Plan.read("title: [").missing).to eq(%w[yaml])
      expect(Plan.read("- a\n- b\n").missing).to eq(%w[yaml])
      expect(Plan.read("").missing).to eq(%w[yaml])
    end
  end

  requirement "安全でない YAML（任意の Ruby の物の指定）を、plan は、読まずに、yaml を足りないキーとして返す" do
    it "返す" do
      expect(Plan.read("title: !ruby/object:Object {}\n").missing).to eq(%w[yaml])
    end
  end

  requirement "題が30字を超えるか、目的が3文以上か、題か目的に番号・日付・パスがある計画を、plan は、欄と理由を返す" do
    it "返す" do
      reasons = ->(key, value) { Plan.read(full.sub(/^#{key}: .*/) { "#{key}: #{value}" }).missing }
      expect([reasons.("title", "あ" * 30), reasons.("purpose", "困る。直る。"), Plan.read("#{full}now: 2-2e\n").missing]).to eq [[], [], []]
      expect(reasons.("title", "あ" * 31)).to eq ["title (over 30 chars)"]
      expect(reasons.("purpose", "一。二。三。")).to eq ["purpose (over 2 sentences)"]
      found = [["title", "2-2e の直し"], ["purpose", "12-22 に決めた。"], ["purpose", "lib/plan.rb が長い。"]].map { reasons.(*it) }
      expect(found).to eq %w[title purpose purpose].map { ["#{it} (has a plan number, date or path)"] }
    end
  end

  requirement "spec の文に前の文を指す言葉がある計画を、plan は、崩れていると扱い、文の番号を理由に返す" do
    it "2語だけを見て、文の番号を返し、主語と長さは見ない" do
      pointing = full.sub("名前がある今までの登録は、そのまま通る", "名前がある今までの登録は、それでも通る")
      expect(Plan.read(pointing).missing).to eq(["spec 2 (has a pointing word: それ)"])
      keep = full.sub("名前がある今までの登録は、そのまま通る", "名前がある今までの登録は、それぞれこの形のまま通る。あれこれ" + "。" + "あ" * 81)
      expect(Plan.read(keep).missing).to eq([])
    end
  end

  requirement "範囲の glob に当たるかを、plan は、** ・フォルダ/** ・ファイルの glob の3つの書き方で返す" do
    it "返す" do
      plan = Plan.read(full)
      expect([plan.in_scope?("app/models/user.rb"), plan.in_scope?("spec/models/user_spec.rb"), plan.in_scope?("app/a.rb")]).to eq [true, true, false]
      expect([Plan.matches?("**", "x/y"), Plan.matches?("doc/**", "doc/a/b"), Plan.matches?("doc/**", "docs/a")]).to eq [true, true, false]
    end
  end
end
