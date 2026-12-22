require_relative "../../test/spec_helper"
require_relative "added_lines"

RSpec.part do
  def lines(diff) = AddedLines.in(diff).map { [it.file, it.number, it.text] }

  def git_diff(name, hunks)
    "diff --git a/#{name} b/#{name}\nindex 1..2 100644\n--- a/#{name}\n+++ b/#{name}\n#{hunks}"
  end

  def git_log(*diffs) = diffs.join

  requirement "足した行の中身が「++ b/」で始まるとき、added_lines は、中身を落とさず、後に続く行も合わせて、元のファイル名と正しい行番号で返す" do
    it "返す" do
      diff = git_diff("doc.md", "@@ -0,0 +1,2 @@\n+++ b/example\n+next line\n")
      expected = [["doc.md", 1, "++ b/example"], ["doc.md", 2, "next line"]]
      expect(lines(diff)).to eq expected
      expect(lines(git_log(diff, git_diff("other.md", "@@ -0,0 +1 @@\n+tail\n")))).to eq expected + [["other.md", 1, "tail"]]
    end
  end

  requirement "名前に空白があるファイルの差分でも、added_lines は、ファイル名の後ろにタブを残さない" do
    it "残さない" do
      diff = git_diff("my doc.md", "@@ -0,0 +1 @@\n+hello\n").sub("+++ b/my doc.md\n", "+++ b/my doc.md\t\n")
      expect(lines(diff)).to eq [["my doc.md", 1, "hello"]]
      expect(lines(git_log(diff, git_diff("plain.md", "@@ -0,0 +1 @@\n+x\n")))).to eq [["my doc.md", 1, "hello"], ["plain.md", 1, "x"]]
    end
  end

  requirement "ふつうの差分では、added_lines は、今までと同じファイル名・行番号・中身を返す" do
    it "返す" do
      first = git_diff("doc.md", "@@ -1,0 +1,2 @@\n+one\n+two\n@@ -5,0 +7 @@\n+seven\n")
      second = git_diff("other.md", "@@ -0,0 +1 @@\n+other\n")
      expected = [["doc.md", 1, "one"], ["doc.md", 2, "two"], ["doc.md", 7, "seven"]]
      expect(lines(first)).to eq expected
      expect(lines(git_log(first, second))).to eq expected + [["other.md", 1, "other"]]
    end
  end
end
