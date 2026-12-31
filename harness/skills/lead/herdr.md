# lead を herdr の中で動かす

SKILL.md の各場面で、herdr ですることを足す。

## リードが始めるとき

- 作業者の ctx は、作業者のステータス行で見る

## リードは、いつも

- space ごとに1人
- `herdr-app do pane.split` には `--pane` を必ず付ける

## リードが端末と画面を操作するとき

`<番号>` は端末の番号で、自分の番号は `$HC_TERMINAL_ID`。

- 端末に文を送る: `hc send <番号> "<文>"`
- 端末の画面を見る: `hc read --lines 40 <番号>`
- 端末の名前を知る: `hc get <番号> --json | jq -r .labels.name`
- 端末の状態を知る: `hc get <番号> --json | jq -r '.status.state // .state'`
- 端末のいるタブの id を知る: `hc get <番号> --json | jq -r '.labels."herdr.tab"'`
- 端末のいる space の id を知る: `hc get <番号> --json | jq -r '.labels."herdr.space"'`
- 端末の pid を知る: `hc get <番号> --json | jq -r .pid`
- 端末の一覧を見る: `hc ls --json | jq -r '.terminals[] | "\(.address) \(.where) \(.status // .state)"'`（名前は `hc get <番号> --json | jq -r .labels.name` で見る）
- 端末のラベルを付け直す: `hc label <番号> <キー>=<値> | jq -c .labels`
- 端末の手が止まるか終わるまで待つ: `hc wait <番号> --timeout 110`
- 端末を終わらせる: `hc kill <番号> >/dev/null`
- 終わった端末の記録を消す: `hc rm <番号>`
- 自分のタブの id と名前、ペインの id を知る: `herdr-app ls | jq -r '.spaces[].tabs[] | select(any(.terminals[]; .terminal==env.HC_TERMINAL_ID)) | .id, .name, (.terminals[] | "\(.terminal) \(.pane)")'`
- タブを作る: `herdr-app do tab.new --space <space の id> --name <名前> --focus false`
- タブを移す（1 が一番左）: `herdr-app do tab.move --id <タブの id> --index 1`
- タブの名前を変える: `herdr-app do tab.rename --id <タブの id> --name <名前>`
- ペインの名前を付ける: `herdr-app do pane.rename --pane <ペインの id> --name <名前>`
- ペインを閉じて、端末を終わらせる: `herdr-app do pane.close --pane <ペインの id>`

## リードが作業者を立てるとき

- 作業者を立てる時は `--plan <計画>` を渡す。gate plan と gate start は start-worker が打つ
- 何も立たない失敗は理由を見てリードが直して打ち直す
- 作業者を別の場所や別の計画の作業に使い回す時は、gate start の前に `worktree=<フォルダ名>`・`folder=<フォルダの絶対パス>`・`task=<計画の番号>` のラベルを付け直す。gate start がラベルで作業者を引くため
- start-worker は、claude の使用量の早さと枠の残りで claude か cxgo を選んで作業者を立てる。図・ユーザーが読む物・レビューの作業には `--claude` を付け、必ず claude で立てる。どちらで立てたかと理由は、成功した時の `agent ...` の行に出る

## リードが作業者の終わりを待つとき

作業者が動いている間は、次の見張りを裏で流す（Bash の `run_in_background`）。作業者の状態が working でなくなったら終わる。

```bash
caffeinate -i sh -c 'sleep 15; while [ "$(hc get <番号> --json | jq -r ".status.state // .state")" = working ]; do sleep 5; done'
```

止まった知らせは、作業者が裏で検査を流している間にも届くので、端末の状態を見てから動く。

## リードが作業者を閉じるとき

- 作業者を閉じる時は `close-worker <名前か番号>` を打つ
