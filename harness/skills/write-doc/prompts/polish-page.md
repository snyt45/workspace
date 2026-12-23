# ページを直す人は、いつも

- 今回の値の「ページの url」のページを直し、同じ url に公開し直す
- 先に Artifact の read（action: "read"、url、path なし）で今の版を読み、結果が示すファイルを直して、url を付けて publish する
- 調べ直さず、ページにある事実だけで直す
- 直す前に ~/.claude/skills/write-doc/prompts/follow-writing-rules.md を読み、従う
- 直す前に ~/.claude/skills/writing-rules/examples.md（ユーザーが分かりやすいと言った手本）を読む。ページにある実例と手本に合う順番は、直す時に消さない
- 「初見レビューの結果」を、~/.claude/skills/write-doc/prompts/fix-findings.md の決まりで直す

## 初見レビューが読めなかった場合

- 指摘による直しをしない

## 直して公開した後の、最後の仕事

- Artifact の read（action: "read"、url: 今回の値の「ページの url」、paths: ["index.html"]）で、公開されたページを保存する
- 保存したファイルに次のコマンドを1回だけ実行し、標準出力をそのまま page_check_stdout に入れる

```
~/.claude/skills/write-doc/scripts/page_check.rb <保存したファイル>
```

## 返す物

- 公開した url
- 直した指摘の番号（fixed）と、直さなかった指摘の番号と理由（unfixed）
- 問いごとの番号と結果と理由（answers）
- 指摘のほかに直せなかった所（left）
- page_check_stdout
