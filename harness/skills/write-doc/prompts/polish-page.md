# ページを直す

Artifact のページ（今回の値の「ページの url」）を直し、同じ url に公開し直す。
先に Artifact の read（action: "read"、url、path なし）で今の版を読み、結果が示すファイルを直して、url を付けて publish する。
調べ直さず、ページにある事実だけで直す。直す前に ~/.claude/skills/write-doc/prompts/follow-writing-rules.md を読み、従う。

今回の値の「初見レビューの結果」を、~/.claude/skills/write-doc/prompts/fix-findings.md の決まりで直す。読めなかった時は、指摘による直しはしない。

直して公開したら、最後の仕事として、~/.claude/skills/write-doc/prompts/read-page.md の読み方で公開されたページを保存する。保存したファイルに次のコマンドを1回だけ実行し、標準出力をそのまま page_check_stdout に入れる。
~/.claude/skills/write-doc/scripts/page_check.rb <保存したファイル>

公開した url と、直せなかった所（left）と page_check_stdout を返す。
