---
name: shelf
description: HTML・PDF を Shelf（Cloudflare R2 ＋ Worker のスマホで読む置き場、https://shelf.snyt45.workers.dev）に上げ、ID と開く URL を返す。同じファイルを上げ直すと同じカードが上書きされる。作った HTML のレポートや PDF をスマホで読みたいとき、「shelfにあげて」「Shelf に上げて」「スマホで読めるようにして」「shelf-put」といった依頼で使う。
---

# shelf

仕事は1つ: 渡された HTML か PDF を Shelf に上げ、ID と URL を返す。

Shelf にあるのは2種類だけ。クリップ（clipping-digest が作る要約のページ）と、ページ（それ以外の単発の HTML・PDF）。

## 呼ぶとき

```
~/work/shelf/bin/shelf-put <ファイル> [タイトル]
~/work/shelf/bin/shelf-rm <ID かファイル>...
```

- 上げ方の細かい指定（ID・`--as`・`<meta>`・環境変数）は `shelf-put --help`、消し方は `shelf-rm --help` を見る
- 上げたら、`shelf-put` が出す ID と URL を返す
- Cowork のシェルでは `~/work/shelf/bin` の代わりに `$HOME/mnt/shelf/bin`。ログインできないので、`$HOME/mnt/shelf/.env`（R2 と D1 の権限のトークン）が要る

## ルール

- 消すのは、頼まれたときだけ行う
- HTML は1ファイルで完結させる。相対パスの CSS・画像・JS は読み込めない（外部 CDN は可）
- 認証は `~/work/shelf/.env`（`CLOUDFLARE_API_TOKEN` と `CLOUDFLARE_ACCOUNT_ID`）。無ければ Mac の `wrangler login` を使う。トークンの中身は表示しない
- 容量の確認で止まったら、`SHELF_ALLOW_EMPTY=1` で通さずに止めて報告する
