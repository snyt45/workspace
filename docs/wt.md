# wt

作業ごとの環境（git の worktree と、その中で動くサーバー）を1コマンドで作って消す。使い方の全部は `wt --help`。

## 毎日の手順

toypo-api で作業 feat/x を始めて、終えるまで（toypo4store-web も同じ。違う所は「web:」の行）。

```sh
cd ~/work/toypo-api
wt new feat/x                    # 作る。JSON が出る（あとで wt ls でも同じ物が見られる）
portless-switch api.toypo        # 向ける。http://api.toypo.localhost をこの worktree にする
                                 #   web: portless-switch web.toypo
open http://api.toypo.localhost  # 開く（JSON の url）
wt cd feat/x                     # 入る（フォルダだけ欲しいときは wt path feat/x）
hc attach feat-x-rails           # 見る（JSON の rails。web: store）
hc-bg restart feat-x-rails       # 起動し直す（JSON の restart）
wt rm feat/x                     # 消す。サーバーとコンテナも止まり、中にいたら main へ移る
```

`wt ls` の値（toypo-api の例）

| 鍵 | 例 | 使う所 |
|---|---|---|
| `url` | `http://api.toypo.localhost` | ブラウザで開く |
| `switch` | `portless-switch api.toypo` | `url` をこの worktree へ向ける |
| `rails`・`sidekiq`（web: `store`、lma: `lma`） | `hc attach feat-x-rails` | サーバーの画面に入る |
| `restart` | `hc-bg restart feat-x-rails` | サーバーを起動し直す |
| `local`・`db`・`redis` | `http://localhost:22000`・`localhost:20000` | 直接つなぐ（DB のクライアントなど） |
| `log` | `.../log/development.log` | Rails のログ |

作業名つきの URL（`http://feat-x.web.toypo.localhost`）は API の CORS で弾かれるので、`url` と `switch` を使う。toypo-lma-builder は API へ vite の proxy を通るので、`url` が作業名つきのまま開ける。

## 道具の地図

| 道具 | すること |
|---|---|
| `wt`（`bin/bin/wt`） | worktree を作る・消す・並べ、`.wt.sh` を動かす。上から USAGE → `cmd_` → `Repository`・`Worktree`・`Recipe` |
| `wt.zsh`（`zsh/.zshrc.d/`） | `wt cd` で移る、`wt rm` の後に main へ移る、herdr の中なら space を開け閉めする |
| `.wt.sh`（`wt/work/<リポジトリ>/`） | そのリポジトリのサーバーを起動・停止し、`wt-info:` を出す。`~/work/<リポジトリ>/.wt.sh` にリンク |
| `hc-bg` | 裏の端末で起動・応答を待つ・起動し直す・止める |
| `portless-switch` | `http://<名前>.localhost` の向き先を、動いている worktree から選ぶ |
| portless の proxy | `*.localhost` を各サーバーへ渡す。LaunchAgent `sh.portless.proxy` でログイン時に起動 |
| `hc` | 端末を持ち続ける。`hc attach` で入る |

## .wt.sh の約束

`wt --help` の「.wt.sh」の節が正本（関数・動く場所・ログ・`wt-info:`・書き方）。

テスト: `test/bin/wt_test.rb`・`test/wt/wt_recipes_test.rb`。全部は `mise run test`。
