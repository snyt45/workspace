require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "scripts/cli"

RSpec.part do
  LINT = File.join(Sandbox::DOTFILES, "harness/skills/writing-rules/scripts/lint.rb")
  DRAFT = "draft.md"

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def lint(text, type: nil)
    @result = sandbox.run_ruby(LINT, *(type ? ["--type", type] : []), sandbox.write(DRAFT, text))
    findings
  end

  def lint_stdin(text)
    @result = sandbox.run_ruby(LINT, input: text)
    findings
  end

  def findings
    @result.stdout.force_encoding("UTF-8").lines(chomp: true).map { it.sub(/\A.*?#{Regexp.escape(DRAFT)}|\A-/, "") }
  end

  def last_run = @result

  requirement "writing-rules は、決まりに反する文書や知らない型を渡されると、行と語か理由を出して 1 で終わる" do
    it "違反を1件ずつ出し、知らない型は道具の名前つきの理由を出す" do
      text = Lint::TextLint
      process = text::PROCESS
      long = "あ" * (text::LONG + 1)
      commas = "あ、" * text::COMMAS + "い"
      note = "（2026-12 の調査）"
      phrase = "付録の一覧の"
      legend = "「★」が付いた"
      repeated = "（注）"
      rows = Array.new(text::REPEAT) { |n| "| #{('a'.ord + n).chr}#{repeated} |" }.join("\n")
      table = [
        [:file, "#{process.first}ではこうしていた。\n", nil, ":1: ", [process.first]],
        [:file, "#{long}\n", nil, ":1: ", [long.length.to_s]],
        [:file, "#{commas}。\n", nil, ":1: ", [text::COMMAS.to_s]],
        [:file, "| 列 |\n|---|\n| #{commas} |\n", nil, ":3: ", [text::COMMAS.to_s]],
        [:file, "こうなる#{note}。\n", nil, ":1: ", [note]],
        [:file, "#{phrase}表を見る。\n", nil, ":1: ", [phrase]],
        [:file, "#{legend}行は特別。\n", nil, ":1: ", [legend]],
        [:file, "| 列 |\n|---|\n#{rows}\n", nil, ":3: ", [repeated, text::REPEAT.to_s]],
        [:file, "ここが本丸です。\n", nil, ":1: ", ["本丸"]],
        [:file, "これは帰結です。\n", nil, ":1: ", ["帰結", text::HARD.fetch("帰結")]],
        [:file, "- 項目\n続きの段落\n", nil, ":2: ", []],
        [:file, "## 背景\n\n**やったこと**\n", "pr", "", ["pr", "確かめ方"]],
        [:file, "## 問題\n\n本文だけ\n## 方針の案\n## 確認したいこと\n", "agenda", ":1: ", ["問題"]],
        [:stdin, "#{process.last}決めた。\n", nil, ":1: ", [process.last]],
      ]
      table.each do |from, document, type, head, words|
        found = from == :stdin ? lint_stdin(document) : lint(document, type:)
        expect([found.size, last_run.exit_code]).to eq([1, 1]), "#{document}: #{found}"
        expect(found.first).to start_with(head)
        expect(found.first).to include(*words) unless words.empty?
      end

      lint("あ\n", type: "none")
      expect([last_run.exit_code, last_run.stdout]).to eq [1, ""]
      expect(last_run.stderr).to start_with("lint: ")
      expect(last_run.stderr).to include("none")
    end
  end

  requirement "writing-rules は、決まりに反しない文書と、調べない所の語には、何も出さず 0 で終わる" do
    it "何も出さない" do
      long = "あ" * (Lint::TextLint::LONG + 1)
      table = [
        ["# 題\n\n答えは、これです。\n", nil],
        ["#{'あ' * (Lint::TextLint::LONG - 1)}。\n", nil],
        ["# #{long}\n\n```\n#{long}\n```\n\n見る https://example.com/#{'a' * 90} 。\n", nil],
        ["肝心な所は、電柱の位置です。\n", nil],
        ["> 仕様書の正本は、帰結です。\n", nil],
        ["- 項目\n  入れ子\n- 次\n| 表 |\n", nil],
        ["## 問題\n\n| 今 |\n|---|\n| 1 |\n## 方針の案\n## 確認したいこと\n", "agenda"],
      ]
      table.each do |document, type|
        expect(lint(document, type:)).to eq([]), document
        expect([last_run.exit_code, last_run.output]).to eq([0, ""]), document
      end
    end
  end
end
