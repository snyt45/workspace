# wt の地図

wt は、作業ごとの環境（git の worktree と、その中で動くサーバー）を1コマンドで作って消す道具。使い方の全部は `wt --help`。

## 物

| 物 | 受け取る物 | すること | 返す物 | 知らないこと |
|---|---|---|---|---|
| `bin/bin/wt` の `Repository` | 今いるフォルダ | main のフォルダを探し、worktree を並べる・足す・消す、ブランチを消すか残すか決める | `Worktree` | `.wt.sh` の中身 |
| `bin/bin/wt` の `Worktree` | フォルダとブランチ | ブランチからフォルダ名、フォルダから URL 用の名前を作り、wt-info とログを読み書きして JSON にする | `{branch, path, wt-info の鍵}` | ほかの worktree |
| `bin/bin/wt` の `Recipe` | `.wt.sh` と関数の名前 | worktree の中で `sh -e` で関数を動かし、出力をログへ | 成功したか | 関数の中身 |
| `bin/bin/wt` の `ProgressLine` | ログ | 端末なら、ログの最後の行を毎秒描く | なし | ログの意味 |
| `zsh/.zshrc.d/wt.zsh` | `wt` の引数 | `wt cd` で移る、`rm` の後に消えたフォルダから main へ移る、herdr の space を開け閉めする | なし | worktree の作り方 |
| `wt/work/<リポジトリ>/.wt.sh` | worktree のフォルダ | サーバーを起動・停止し、`wt-info:` を出す | `wt-info:` の行 | git、ほかの worktree |
| `hc-bg` | 役とコマンド、端末の名前 | 裏の端末を起動・待つ・起動し直す・止める | 端末の名前 | wt |

`.wt.sh` は `scripts/link` で `~/work/<リポジトリ>/.wt.sh` にリンクされる。

## 作ってから消すまで

```
wt new feat/x
  → ~/work/worktrees/<リポジトリ>/feat-x に worktree を作る（ブランチが無ければ origin/HEAD から）
  → .wt.sh の wt_setup を worktree の中で動かす（出力は .git/worktrees/feat-x/wt.log）
      wt copy-from-main で .env などを写す → 依存を入れる → hc-bg start でサーバー → hc-bg wait
  → ログの wt-info: の行を .git/worktrees/feat-x/wt-info に残し、JSON で出す
wt ls      → 各 worktree の JSON（wt-info つき）
wt rm feat/x
  → 未コミットの変更があれば止まる（-f で捨てる）
  → .wt.sh の wt_teardown（hc-bg stop、コンテナを消す）
  → worktree を消し、ほかに無いコミットが無ければブランチも消す
```

`wt-info` の `url` は、ブラウザで開いて使える URL。toypo4store-web と toypo-api は、作業名つきの URL（`http://feat-x.web.toypo.localhost`）だと API の CORS で弾かれるので、作業名なしの URL と、そこをこの worktree へ向ける `switch` のコマンド（例: `portless-switch web.toypo`）を出す。toypo-lma-builder は API へ vite の proxy を通るので、作業名つきの URL のまま開ける。

## .wt.sh の約束

- main のフォルダの直下に置き、`.git/info/exclude` に足す
- `wt_setup`・`wt_teardown` の2つの関数を書く（無い関数は飛ばす）
- どちらも worktree のトップで `sh -e` で動く。1つでも失敗したら wt は止まり、ログの最後の5行を出す
- 出力は画面でなくログへ行く。`wt-info: key=value` の行だけが `wt new`・`wt ls` の JSON に載る
- 中で使える: `wt copy-from-main <path>...`・`wt main`・`wt name`・`wt free-port <port>`。値を返す物は `$(...)` で受け、`wt_setup` の中で名前を付ける
- `wt free-port` は、ほかの worktree の wt-info に `localhost:<port>` と書いたポートを飛ばす。使うポートは wt-info に出す
- 分岐と計算は書かない。コマンドを上から並べる（要る計算は wt に入口を足す。サーバーを待つ `until … sleep` だけは置く）

## テスト

`scripts/test/wt_test.rb`（wt と wt.zsh）、`scripts/test/wt_recipes_test.rb`（.wt.sh 3本）。全部は `mise run test`。
