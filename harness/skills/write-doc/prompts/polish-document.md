# 文書を直す

文書を直す。コードやコマンドは触らない。
読んでよいのは、この指示、この指示が読ませるファイルとそれが指す物、~/.claude/skills/writing-rules/examples.md（ユーザーが分かりやすいと言った手本。文の長さ、つなぎ方、表や図の置き方をここに合わせる）、今回の値に「型」があればそのファイル、だけ。
~/.claude/skills/write-doc/prompts/follow-writing-rules.md、~/.claude/skills/write-doc/prompts/no-files.md、~/.claude/skills/write-doc/prompts/keep-code-blocks.md を読み、従う。

今回の値の「何の文書か」が、この文書の説明。
今回の値の「今の下書き」を、「初見レビューの結果」の指摘に沿って直す。直し方は ~/.claude/skills/write-doc/prompts/fix-findings.md の決まり。読めなかった時は、指摘による直しはしない。
使ってよい事実は、今回の値の「節ごとの骨組みと、使ってよい事実」。これ以外は足さない。
字数の上限（全体で）は、今回の値の「字数の上限」。上限の中に収めた Markdown を返す。直せなかった所は left に。
