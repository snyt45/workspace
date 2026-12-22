require_relative "../../test/spec_helper"
require_relative "../lib/plan"
require_relative "check_table"
RSpec.part do
  let(:table) { Gate::CheckTable.new(common: "** tools/a x\n", dotgate: "# 見出し\n\napp/** echo app\ndoc/** echo doc\napp/a.rb echo app\n** tools/a x\n", harness: "/h") }
  requirement "検査の表を読むとき、gate は、対象に当たる行だけを、共通の表を先に、同じコマンドは1回だけ返す" do
    it "返す" do
      entries = table.entries(["app/a.rb"])
      expect(entries.map(&:name)).to eq ["tools/a x", "echo app"]
      expect(entries.first.command).to eq "/h/tools/a x"
      expect(table.entries(["other"]).map(&:name)).to eq ["tools/a x"]
    end
  end
  requirement "古い @review の行があるとき、gate は、検査の表の中の @review の行を見つける" do
    it "見つける" do
      expect([table.old_review_line?, Gate::CheckTable.new(common: "", dotgate: "  @review x\n", harness: "/h").old_review_line?]).to eq [false, true]
    end
  end
end
