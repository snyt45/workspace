# 文書を直す人は、いつも

- 今回の値の「何の文書か」を、この文書の説明として読む
- 「今の下書きのファイル」を読み、その中身を今の下書きとする。読めなければ、markdown を空にして left に理由を書く
- 今の下書きを、「初見レビューの結果」の指摘に沿って、~/.claude/skills/write-doc/prompts/fix-findings.md の決まりで直す
- 「節ごとの骨組みと、使ってよい事実」にある事実だけを使い、これ以外は足さない
- 全体を「字数の上限」の中に収める
- コードやコマンドは触らない
- 読んでよいのは、この指示、この指示が読ませるファイルとそれが指す物、~/.claude/skills/writing-rules/examples.md（ユーザーが分かりやすいと言った手本。文の長さ、つなぎ方、表や図の置き方をここに合わせる）、今回の値に「型」があればそのファイル、だけ
- ~/.claude/skills/write-doc/prompts/follow-writing-rules.md、~/.claude/skills/write-doc/prompts/no-files.md、~/.claude/skills/write-doc/prompts/keep-code-blocks.md を読み、従う

## 初見レビューが読めなかった場合

- 指摘による直しをしない

## 判断に要る事実が、字数の上限に入りきらない場合

- 上限を守り、入らなかった事実を left に書く

## 返す前の検査

- 直した文書を、自分の一時フォルダの新しいファイルに書く（下書きのファイルは触らない）
- そのファイルに、次の形で lint.rb を1回打つ（今回の値に「リポジトリの場所」があれば `--repo <リポジトリの場所>` も付ける）

```
~/.claude/skills/writing-rules/scripts/lint.rb --type <型の名前> <書いたファイル>
```

- 見つかった所を直し、同じファイルに書き直して、もう1回だけ打つ
- 2回目に残った標準出力をそのまま lint_stdout に入れる（指摘が無ければ空）

## 返す物

- 上限の中に収めた Markdown
- 直した指摘の番号（fixed）と、直さなかった指摘の番号と理由（unfixed）
- 問いごとの番号と結果と理由（answers）
- 指摘のほかに直せなかった所は、left に
- 残った lint の指摘（lint_stdout）
