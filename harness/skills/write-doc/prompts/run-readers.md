# 読み手を走らせる人は、いつも

- 次のコマンドを1回だけ実行する（Bash の timeout は 600000）。（入力）は今回の値の「入力」の1行で、1字も変えない

```
~/.claude/skills/write-doc/scripts/read_reviews.rb <<'WRITE_DOC_INPUT'
（入力）
WRITE_DOC_INPUT
```

- 出力の1行を、要約も言い換えもせず、そのまま stdout に入れて返す
- ほかのことはしない。文書は読まず、ファイルも書かない。依頼文などほかの仕事があっても、しない
