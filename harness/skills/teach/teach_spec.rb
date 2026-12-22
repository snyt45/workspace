require "json"
require "rbconfig"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "scripts/quiz_source"

RSpec.part do
  QUIZ_FORM = File.join(Sandbox::DOTFILES, "harness/skills/teach/scripts/quiz_form.rb")
  QUIZ_GRADE = File.join(Sandbox::DOTFILES, "harness/skills/teach/scripts/quiz_grade.rb")
  WHY = ["末尾の要素を返す。", "先頭の要素とは違う。"]
  OPTIONS = %w[A B C わからない]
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

  def grade(answer, source: QuizSource::KEY_PREFIX + JSON.generate("Q1" => { "answer" => "last", "why" => WHY.join }))
    metadata = source ? { "source" => source } : {}
    options = ["last", "first", QuizSource::UNSURE].map { { "label" => it } }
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

  requirement "teach は、問いが2つ以上だと、問いを止めて1つにするよう返す" do
    it "2つの問いを止め、1回に1つだけと数を出す" do
      result = hook([["Q1", OPTIONS], ["Q2", OPTIONS]], %q(quiz:{"Q1":{"answer":"A","why":"理由。"},"Q2":{"answer":"A","why":"理由。"}}))
      expect(result.exit_code).to eq 2
      expect(reasons(result)).to eq ["問いは1回に1つだけ（いまは2つ）。採点しない問いとも混ぜない"]
    end
  end

  requirement "teach は、選択肢が4つでないか、最後が わからない でないと、問いを止める" do
    it "3つのときと、わからない が最後でないとき、数と最後を出して止める" do
      results = [%w[A B わからない], %w[わからない A B C]].map { hook([["Q1", it]], SOURCE) }
      expect(results.map(&:exit_code)).to eq [2, 2]
      expect(results.map { reasons(it).join }).to eq [
        "選択肢は4つで、最後を「わからない」にする（いまは3つで、最後は「わからない」）",
        "選択肢は4つで、最後を「わからない」にする（いまは4つで、最後は「C」）",
      ]
    end
  end

  requirement "teach は、quiz: の後が問いを鍵にした JSON として読めないと、問いを止める" do
    it "壊れた JSON と配列を、読めない理由で止める" do
      results = ["quiz:answer=A", 'quiz:["A"]'].map { hook([["Q1", OPTIONS]], it) }
      expect(results.map(&:exit_code)).to eq [2, 2]
      expect(results.map { reasons(it) }).to eq [["metadata.source の quiz: の後が、問いの文を鍵にした JSON として読めない"]] * 2
    end
  end

  requirement "teach は、鍵が問いの文と一字一句同じでないか、answer か why が無いと、問いを止める" do
    it "空白の付いた鍵と answer の無い鍵と why の無い鍵を止める" do
      questions = [["Q1", OPTIONS]]
      results = [%q(quiz:{"Q1 ":{"answer":"A","why":"理由。"}}), %q(quiz:{"Q1":{"why":"理由。"}}), %q(quiz:{"Q1":{"answer":"A"}})].map { hook(questions, it) }
      expect(results.map(&:exit_code)).to eq [2, 2, 2]
      expect(results.map { reasons(it).first }).to eq [
        "metadata.source の鍵が、問いの文「Q1」と一字一句同じではない",
        "鍵に answer が無い",
        "鍵に why が無い",
      ]
    end
  end

  requirement "teach は、answer が わからない 以外の選択肢の label のどれとも違うと、問いを止める" do
    it "選択肢に無い D と わからない を answer にすると止める" do
      results = %w[D わからない].map { |answer| hook([["Q1", OPTIONS]], %Q(quiz:{"Q1":{"answer":"#{answer}","why":"理由。"}})) }
      expect(results.map { reasons(it).first }).to eq [
        "answer「D」が、「わからない」以外の選択肢の label のどれとも同じではない",
        "answer「わからない」が、「わからない」以外の選択肢の label のどれとも同じではない",
      ]
    end
  end

  requirement "teach は、太字が わからない を除く選択肢の一部にだけあると、問いを止める" do
    it "太字が一部の選択肢にだけあるとき、そろえるよう返す" do
      result = hook([["Q1", %w[**A** B C わからない]]], %q(quiz:{"Q1":{"answer":"**A**","why":"理由。"}}))
      expect([result.exit_code, reasons(result)]).to eq [2, [BOLD]]
    end
  end

  requirement "teach は、直す所が複数あると、直す所を全部まとめて返す" do
    it "選択肢の数と why の欠けと answer を一度に返す" do
      result = hook([["Q1", %w[A B わからない]]], %q(quiz:{"Q1":{"answer":"D"}}))
      expect(result.exit_code).to eq 2
      expect(reasons(result)).to eq [
        "選択肢は4つで、最後を「わからない」にする（いまは3つで、最後は「わからない」）",
        "鍵に why が無い",
        "answer「D」が、「わからない」以外の選択肢の label のどれとも同じではない",
      ]
      expect(result.stderr).to end_with("#{FOOTER}\n")
    end
  end

  requirement "teach は、quiz に答えると、正解と解説を1文ずつ別の行でユーザーに見せる" do
    it "正解・不正解・わからない のどれでも、答えでなく正解の label と、解説の2文を別々の行に出す" do
      ["last", "first", QuizSource::UNSURE].each do |answer|
        lines = shown(grade(answer))
        expect(lines.drop(1)).to include(a_string_including("last")), answer
        expect(WHY.map { |sentence| lines.index { it.include?(sentence) } }.uniq.compact.size).to eq(2), answer
      end
    end
  end

  requirement "teach は、答えが正解か不正解か わからない かで、判定の行を変え、不正解には答えを添える" do
    it "3つの答えで判定の行が違い、わからない は不正解の言い方にしない" do
      right, wrong, unsure = ["last", "first", QuizSource::UNSURE].map { shown(grade(it)).first }
      expect([right, wrong, unsure].uniq.size).to eq 3
      expect(wrong).to include("first")
      expect(unsure).not_to eq wrong.sub("first", QuizSource::UNSURE)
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
      script = 'ARGV.replace(["--help"]); $stdout = File.open(File::NULL, "w"); load ENV.fetch("HOOK"); STDOUT.print QuizGrade::NEXT_STEP'
      next_step = sandbox.run([RbConfig.ruby, "-e", script], env: { "HOOK" => QUIZ_GRADE }).stdout
      expect(output["additionalContext"]).to eq next_step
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
      result = grade("last", source: "#{QuizSource::KEY_PREFIX}{")
      expect([result.exit_code, result.stdout, result.stderr.lines.size]).to eq [1, "", 1]
    end
  end
end
