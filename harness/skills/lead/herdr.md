# lead を herdr の中で動かす

SKILL.md の各場面で、herdr ですることを足す。

## リードが始めるとき

- 最初に `hc --skill` を読む。画面を操作する前に `herdr-app --skill` を読む
- 自分（`$HC_TERMINAL_ID`）のいるタブを `herdr-app ls` で見て、`lead` でなければ `tab.rename --id <タブの id> --name lead` にする
- 自分のタブを `tab.move --id <タブの id> --index 1` で、space の一番左に置く
  - なぜ: サイドバーは、一番左のタブの最初の端末の場所で、space の名前と親子を決める。作業者のタブが左に来ると、worktree の space が入れ子にならない
- 使用量は `~/.claude/statusline.rb usage` で見る。作業者の ctx は、作業者のステータス行で見る

## リードは、いつも

- space ごとに1人。作業者は、同じ space の `workers <space の名前>` タブにペインで並べる
- `tab.new` には `--space`、`pane.split` と `pane.close` には `--pane`、`tab.rename` と `tab.move` には `--id` を必ず付ける
- 立てるときは `--focus false` を付ける
- 番号は、コマンドの中にだけ書く。送り主の番号は、`hc ls --json` の `labels.name` で名前に直して読む

## リードが作業者を立てるとき

- `start-worker [--separate] [--model <別名>] [--task <計画の番号>] <フォルダ>` を打つ。作業の文は標準入力で渡す。使い方は `start-worker --help`
- 何も立たなかった失敗（端末の番号が出ない。6人いる・フォルダが無い・文が空など）は、理由を見てリードが直し、打ち直す
- 立った後の失敗（端末の番号が出る）は、作業の文を送り直さず、端末を閉じず、理由と画面の終わりをユーザーに知らせる
- 作業者の名前と番号は、成功した時に出る
- 作業者を別の場所や別の計画の作業に使い回す時は、`hc label <番号> worktree=<フォルダ名>` と `hc label <番号> task=<計画の番号>` で付け直す
- Max の使用量が上がると、start-worker は作業者の一部を cxgo で立てる（段階は start-worker の `agent_choice.rb` の表）。どちらで立てたかと使用量は、成功した時の `agent ...` の行に出る
