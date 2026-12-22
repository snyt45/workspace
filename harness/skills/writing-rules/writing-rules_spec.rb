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

  requirement "writing-rules は、決まりに反しない文書なら、何も出さず 0 で終わる" do
    it "何も出さない" do
      expect(lint("# 題\n\n答えは、これです。\n")).to eq []
      expect([last_run.exit_code, last_run.output]).to eq [0, ""]
    end
  end

  requirement "writing-rules は、経緯の言葉を見つけると、行と語を出して 1 で終わる" do
    it "経緯の言葉を拾う" do
      word = Lint::TextLint::PROCESS.first
      found = lint("#{word}ではこうしていた。\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include(word)
      expect(last_run.exit_code).to eq 1
    end
  end

  requirement "writing-rules は、上限を超える長い文を見つけるが、見出し・コード・URL は除く" do
    it "長い文だけを拾う" do
      long = "あ" * (Lint::TextLint::LONG + 1)
      found = lint("#{long}\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include(long.length.to_s)
      expect(lint("#{'あ' * (Lint::TextLint::LONG - 1)}。\n")).to eq []
      skipped = "# #{long}\n\n```\n#{long}\n```\n\n見る https://example.com/#{'a' * 90} 。\n"
      expect(lint(skipped)).to eq []
    end
  end

  requirement "writing-rules は、1 文か 1 マスに「、」が 4 つ以上あると見つける" do
    it "文と表のマスの両方を拾う" do
      commas = "あ、" * Lint::TextLint::COMMAS + "い"
      found = lint("#{commas}。\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include(Lint::TextLint::COMMAS.to_s)
      cell = lint("| 列 |\n|---|\n| #{commas} |\n")
      expect(cell.size).to eq 1
      expect(cell.first).to start_with(":3: ")
      expect(cell.first).to include(Lint::TextLint::COMMAS.to_s)
    end
  end

  requirement "writing-rules は、文末の出どころの注記を見つける" do
    it "注記を拾う" do
      note = "（2026-12 の調査）"
      found = lint("こうなる#{note}。\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include(note)
    end
  end

  requirement "writing-rules は、読み手に別の場所を探させる言い方を見つける" do
    it "別の場所を指す言い方を拾う" do
      phrase = "付録の一覧の"
      found = lint("#{phrase}表を見る。\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include(phrase)
    end
  end

  requirement "writing-rules は、印を文で説明しているのや、表のマスに同じ注記がくり返されるのを見つける" do
    it "印の説明と、くり返す注記を拾う" do
      legend = "「★」が付いた"
      found = lint("#{legend}行は特別。\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include(legend)
      note = "（注）"
      rows = Array.new(Lint::TextLint::REPEAT) { |n| "| #{('a'.ord + n).chr}#{note} |" }.join("\n")
      table = lint("| 列 |\n|---|\n#{rows}\n")
      expect(table.size).to eq 1
      expect(table.first).to start_with(":3: ")
      expect(table.first).to include(note, Lint::TextLint::REPEAT.to_s)
    end
  end

  requirement "writing-rules は、比喩のビジネス表現を見つけ、別の語は拾わない" do
    it "比喩の言葉だけを拾う" do
      word = "本丸"
      found = lint("ここが#{word}です。\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include(word)
      expect(lint("肝心な所は、電柱の位置です。\n")).to eq []
    end
  end

  requirement "writing-rules は、業務文書で使わない硬い語を見つけて言い換えを添え、引用の行は拾わない" do
    it "硬い語を拾い、引用の行は通す" do
      word = "帰結"
      found = lint("これは#{word}です。\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include(word, Lint::TextLint::HARD.fetch(word))
      expect(lint("> 仕様書の正本は、#{word}です。\n")).to eq []
    end
  end

  requirement "writing-rules は、箇条書きの直後に空行なしで続く段落を見つける" do
    it "続く段落を拾い、入れ子と表は拾わない" do
      found = lint("- 項目\n続きの段落\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":2: ")
      expect(lint("- 項目\n  入れ子\n- 次\n| 表 |\n")).to eq []
    end
  end

  requirement "writing-rules は、--type で型の必ず要る見出しが無いことを見つける" do
    it "型の見出しの欠けを拾う" do
      found = lint("## 背景\n\n**やったこと**\n", type: "pr")
      expect(found.size).to eq 1
      expect(found.first).to include("pr", "確かめ方")
      expect(last_run.exit_code).to eq 1
    end
  end

  requirement "writing-rules は、--type agenda で「問題」に表が無いことを見つける" do
    it "表の無い問題を拾い、表のある問題は通す" do
      found = lint("## 問題\n\n本文だけ\n## 方針の案\n## 確認したいこと\n", type: "agenda")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include("問題")
      expect(last_run.exit_code).to eq 1
      table = "## 問題\n\n| 今 |\n|---|\n| 1 |\n## 方針の案\n## 確認したいこと\n"
      expect(lint(table, type: "agenda")).to eq []
    end
  end

  requirement "writing-rules は、ファイルを渡さなければ標準入力を読む" do
    it "標準入力を調べる" do
      word = Lint::TextLint::PROCESS.last
      found = lint_stdin("#{word}決めた。\n")
      expect(found.size).to eq 1
      expect(found.first).to start_with(":1: ")
      expect(found.first).to include(word)
    end
  end

  requirement "writing-rules は、知らない型を渡されると道具の名前つきの理由を出して 1 で終わる" do
    it "知らない型を止める" do
      missing = "none"
      lint("あ\n", type: missing)
      expect(last_run.exit_code).to eq 1
      expect(last_run.stdout).to eq ""
      expect(last_run.stderr).to start_with("lint: ")
      expect(last_run.stderr).to include(missing)
    end
  end
end
