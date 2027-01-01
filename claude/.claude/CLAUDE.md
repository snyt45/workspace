# CLAUDE.md（ユーザー共通）

Obsidian vault（my-vault）からは、どの会話でも使う2つだけを読み込む。vault のフォルダで始めた会話は、vault の CLAUDE.md も読み込む。

@~/Library/Mobile\ Documents/iCloud~md~obsidian/Documents/my-vault/AIOS/me.md
@~/Library/Mobile\ Documents/iCloud~md~obsidian/Documents/my-vault/Atlas/Toypo\ リポジトリ地図.md

@~/.claude/skills/nihongo/ALWAYS.md
@~/.claude/skills/design-principles/SKILL.md
@~/.claude/skills/project-goals/SKILL.md
@~/.claude/skills/empirical-research/SKILL.md

## 人が見る物は、渡した後に critic が見る
- 画面・図・資料・PR の説明・人に送る文が出来たら、Agent（subagent_type `critic`）を1回だけ呼び、終わりを待たずに物を渡す。渡すのは、物（パス・URL・本文）と、誰が何のために見るかだけ。画像は撮らなくてよく、経緯や自分の見立ては書かない
- 指摘が届いたら、事実と依頼に合う指摘だけを直し（依頼に無い項目は足さない）、直して渡し直す。直す所が無ければ何も伝えず、見られなかったと返ったら、そう一言伝える
- 会話の返事、コードだけの変更、write-doc で作った物（ページ・資料・PR の説明）では呼ばない
- 人が見る物を直して渡す時は、何を直したかと、まだ弱い所を、3行までで伝える

## 言葉の書き方
- git のブランチは「ブランチ」、キーは Cmd・Option・Shift・Ctrl と名前で書く（「枝」や記号の ⌘⌥⇧⌃ は使わない）
