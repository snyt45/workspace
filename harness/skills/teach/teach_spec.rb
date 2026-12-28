require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  QUIZ_FORM = File.join(Sandbox::DOTFILES, "harness/skills/teach/scripts/quiz_form.rb")
  QUIZ_GRADE = File.join(Sandbox::DOTFILES, "harness/skills/teach/scripts/quiz_grade.rb")
  WHY = ["末尾の要素を返す。", "先頭の要素とは違う。"]
  UNSURE = "わからない"
  OPTIONS = ["A", "B", "C", UNSURE]
  SOURCE = %q(quiz:{"Q1":{"answer":"A","why":"理由。"}})
  BOLD = "太字は、「わからない」を除く選択肢の全部に付けるか、全部に付けない"
  FOOTER = "直し方は skills/teach/quiz.md"

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def hook(questions, source = nil)
    input = questions.map { |text, labels| { "question" => text, "options" => labels.map { { "label" => it } } } }
    payload = { "questions" => input }
    payload["metadata"] = { "source" => source } unless source.nil?
    sandbox.run_ruby(QUIZ_FORM, input: JSON.generate("tool_input" => payload))
  end

  def reasons(result) = result.stderr.delete_prefix("【skills/teach】").lines(chomp: true) - [FOOTER]

  def grade(answer, source: "quiz:" + JSON.generate("Q1" => { "answer" => "last", "why" => WHY.join }))
    metadata = source ? { "source" => source } : {}
    options = ["last", "first", UNSURE].map { { "label" => it } }
    input = { "questions" => [{ "question" => "Q1", "options" => options }], "metadata" => metadata }
    sandbox.run_ruby(QUIZ_GRADE, input: JSON.generate("tool_input" => input, "tool_response" => { "answers" => { "Q1" => answer } }))
  end

  def shown(result) = result.json.fetch("systemMessage").lines(chomp: true)

  requirement "teach は、形が決まりどおりの quiz だと、問いを止めずに通す" do
    it "素の選択肢と、全部に太字を付けた選択肢を通す" do
      plain = hook([["Q1", OPTIONS]], SOURCE)
      bold = hook([["Q1", %w[**A** **B** **C** わからない]]], %q(quiz:{"Q1":{"answer":"**B**","why":"理由。"}}))
      expect([plain, bold].map { [it.exit_code, it.output] }).to eq [[0, ""], [0, ""]]
    end
  end

  requirement "teach は、quiz: で始まらない問いだと、形を調べずに通す" do
    it "metadata の無い問いと source が メモ の問いを通す" do
      results = [hook([["好みは", %w[案1 案2]]]), hook([["Q1", %w[A B]]], "メモ")]
      expect(results.map { [it.exit_code, it.output] }).to eq [[0, ""], [0, ""]]
    end
  end

  requirement "teach は、quiz の形が決まりに反すると、問いを止めて直す所を全部返す" do
    it "問いの数、選択肢、鍵の形ごとに、直す所を出す" do
      one = [["Q1", OPTIONS]]
      two = [["Q1", OPTIONS], ["Q2", OPTIONS]]
      key = ->(json) { "quiz:#{json}" }
      count = ->(size, last) { "選択肢は4つで、最後を「わからない」にする（いまは#{size}つで、最後は「#{last}」）" }
      unreadable = "metadata.source の quiz: の後が、問いの文を鍵にした JSON として読めない"
      mismatch = ->(answer) { "answer「#{answer}」が、「わからない」以外の選択肢の label のどれとも同じではない" }
      table = [
        [two, key.('{"Q1":{"answer":"A","why":"理由。"},"Q2":{"answer":"A","why":"理由。"}}'), ["問いは1回に1つだけ（いまは2つ）。採点しない問いとも混ぜない"]],
        [[["Q1", %w[A B わからない]]], SOURCE, [count.(3, "わからない")]],
        [[["Q1", %w[わからない A B C]]], SOURCE, [count.(4, "C")]],
        [one, "quiz:answer=A", [unreadable]],
        [one, 'quiz:["A"]', [unreadable]],
        [one, key.('{"Q1 ":{"answer":"A","why":"理由。"}}'), ["metadata.source の鍵が、問いの文「Q1」と一字一句同じではない"]],
        [one, key.('{"Q1":{"why":"理由。"}}'), ["鍵に answer が無い"]],
        [one, key.('{"Q1":{"answer":"A"}}'), ["鍵に why が無い"]],
        [one, key.('{"Q1":{"answer":"D","why":"理由。"}}'), [mismatch.("D")]],
        [one, key.('{"Q1":{"answer":"わからない","why":"理由。"}}'), [mismatch.("わからない")]],
        [[["Q1", %w[**A** B C わからない]]], key.('{"Q1":{"answer":"**A**","why":"理由。"}}'), [BOLD]],
        [[["Q1", %w[A B わからない]]], key.('{"Q1":{"answer":"D"}}'), [count.(3, "わからない"), "鍵に why が無い", mismatch.("D")]],
      ]
      table.each do |questions, source, expected|
        result = hook(questions, source)
        expect([result.exit_code, reasons(result)]).to eq([2, expected]), source
        expect(result.stderr).to end_with("#{FOOTER}\n")
      end
    end
  end

  requirement "teach は、quiz に答えると、正解と解説を1文ずつ別の行でユーザーに見せる" do
    it "正解・不正解・わからない のどれでも、答えでなく正解の label と、解説の2文を別々の行に出す" do
      ["last", "first", UNSURE].each do |answer|
        lines = shown(grade(answer))
        expect(lines.drop(1)).to include(a_string_including("last")), answer
        expect(WHY.map { |sentence| lines.index { it.include?(sentence) } }.uniq.compact.size).to eq(2), answer
      end
    end
  end

  requirement "teach は、答えが正解か不正解か わからない かで、判定の行を変え、不正解には答えを添える" do
    it "3つの答えで判定の行が違い、わからない は不正解の言い方にしない" do
      right, wrong, unsure = ["last", "first", UNSURE].map { shown(grade(it)).first }
      expect([right, wrong, unsure].uniq.size).to eq 3
      expect(wrong).to include("first")
      expect(unsure).not_to eq wrong.sub("first", UNSURE)
    end
  end

  requirement "teach は、選択肢に無い自由回答だと、正解と解説を見せずに Claude に採点を任せる" do
    it "自由回答には Claude の名前を出し、正解も解説も出さない" do
      message = shown(grade("最後の要素")).join("\n")
      expect(message).to include("Claude")
      expect(message).not_to include("last", *WHY)
    end
  end

  requirement "teach は、採点した後、Claude に次の進め方を伝える" do
    it "PostToolUse の追加の文脈を返す" do
      output = grade("last").json.fetch("hookSpecificOutput")
      expect(output["hookEventName"]).to eq "PostToolUse"
      expect(output["additionalContext"]).not_to be_empty
    end
  end

  requirement "teach は、採点の鍵が無い問いだと、何も出さない" do
    it "metadata の無い問いには、出力なしで終わる" do
      result = grade("last", source: nil)
      expect([result.exit_code, result.output]).to eq [0, ""]
    end
  end

  requirement "teach は、採点に失敗すると、理由を stderr に1行出して exit 1 で終わる" do
    it "鍵の JSON が壊れていると、何も見せずに失敗する" do
      result = grade("last", source: "quiz:{")
      expect([result.exit_code, result.stdout, result.stderr.lines.size]).to eq [1, "", 1]
    end
  end
end
