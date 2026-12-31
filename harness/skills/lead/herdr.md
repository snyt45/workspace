# lead を herdr の中で動かす

SKILL.md の各場面で、herdr ですることを足す。

## リードが始めるとき

- 作業者の ctx は、作業者のステータス行で見る

## リードは、いつも

- space ごとに1人。作業者は、同じ space の `workers <space の名前>` タブにペインで並べる
- `herdr-app do pane.split` には `--pane` を必ず付ける
- 番号は、コマンドの中にだけ書く。送り主の番号は、名前に直して読む

## リードが端末と画面を操作するとき

下に打ち方が無い操作をする時だけ、`hc --skill`（端末）か `herdr-app --skill`（画面）を読む。`<番号>` は端末の番号で、自分の番号は `$HC_TERMINAL_ID`。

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

- 使い方は `start-worker --help`
- 作業者を立てる時は `--plan <計画>` を渡す。gate plan と gate start は start-worker が打つ
- 何も立たない失敗は理由を見てリードが直して打ち直し、立った後の失敗は作業の文を送り直さず、端末を閉じず、理由と画面の終わりをユーザーに知らせる
- 作業者を別の場所や別の計画の作業に使い回す時は、gate start の前に `worktree=<フォルダ名>`・`folder=<フォルダの絶対パス>`・`task=<計画の番号>` のラベルを付け直す。gate start がラベルで作業者を引くため
- start-worker は、claude の使用量の早さと枠の残りで claude か cxgo を選んで作業者を立てる。図・ユーザーが読む物・レビューの作業には `--claude` を付け、必ず claude で立てる。どちらで立てたかと理由は、成功した時の `agent ...` の行に出る

## リードが作業者を閉じるとき

- `close-worker <名前か番号>` を打つ
- 閉じてよいのは、その作業を main に取り込むか、PR を出すか、取りやめた後。コードを変えない作業は、結果を受け取った後
- 閉じてよい作業者は、自分が lead の作業者だけ
