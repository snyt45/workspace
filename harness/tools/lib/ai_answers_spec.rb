require_relative "../../test/spec_helper"
require_relative "ai_answers"

RSpec.part do
  requirement "ai_answers は、名前と項目から、必須の項目を全部並べた object の形を作る" do
    it "なる" do
      expect(AiAnswers.list_of(:findings, text: AiAnswers::TEXT)).to eq(
        { type: "object", required: [:findings], properties: { findings: { type: "array", items: { type: "object", required: [:text], properties: { text: { type: "string" } } } } } }
      )
    end
  end
end
