# portless-switch

git の worktree（同じリポジトリの、別の作業フォルダ）ごとに、開発サーバーが `http://a.api.localhost` のような URL で動く。
portless-switch は、いつも同じ URL `http://api.localhost` を開いたときに、どの worktree のサーバーが応答するかを切り替える。
応答するサーバーを「接続先」と呼ぶ。worktree のサーバーを止めるスクリプトは、止める worktree の名前を `--stopped` で渡す。

例の読み方: `$` の行が打ったコマンド、続く行が画面に出た物。`api> b` は、人が一覧で b を選んだこと。
● は現在の接続先、`(not set)` は接続先が無いこと、`(exit 1)` はコマンドが失敗で終わったこと。

どの例も、次の状態から始める。「起動」は、上から起動した順に並ぶ。

```状態
起動  http://main.api.localhost
起動  http://a.api.localhost
起動  http://b.api.localhost
起動  http://a.web.toypo.localhost
接続  http://api.localhost -> http://main.api.localhost
```

## worktree の名前を渡すと、portless-switch は、接続先を指定された worktree のサーバーに変える

```console
$ portless-switch api b
http://api.localhost -> http://b.api.localhost
$ portless-switch web.toypo a
http://web.toypo.localhost -> http://a.web.toypo.localhost
$ portless-switch
http://api.localhost       -> http://b.api.localhost
http://web.toypo.localhost -> http://a.web.toypo.localhost
```

## URL を渡すと、portless-switch は、サーバーが起動しているかを確かめずに、接続先を渡された URL に変える

```console
$ portless-switch api http://localhost:3000
http://api.localhost -> http://localhost:3000
$ portless-switch web.toypo http://dev.local:8080/
http://web.toypo.localhost -> http://dev.local:8080
$ portless-switch
http://api.localhost       -> http://localhost:3000
http://web.toypo.localhost -> http://dev.local:8080
```

## URL の名前（api など）だけを渡すと、portless-switch は、一覧で選ばれた worktree に接続先を変える

```console
$ portless-switch api
Point http://api.localhost at:
api> b
● main   http://main.api.localhost
  a      http://a.api.localhost
  b      http://b.api.localhost
http://api.localhost -> http://b.api.localhost
```

## 一覧で選ばずに Esc を押すと、portless-switch は、接続先を変えずに終わる

```console
$ portless-switch api
Point http://api.localhost at:
api> (Esc)
● main   http://main.api.localhost
  a      http://a.api.localhost
  b      http://b.api.localhost
(exit 1)
$ portless-switch
http://api.localhost       -> http://main.api.localhost
http://web.toypo.localhost -> (not set)
```

## 止める worktree が接続先のとき、portless-switch は、最後に起動した別の worktree に接続先を変える

```console
$ portless-switch api --stopped main
http://api.localhost -> http://b.api.localhost
$ portless-switch
http://api.localhost       -> http://b.api.localhost
http://web.toypo.localhost -> (not set)
```

起動中の worktree がほかに無く、接続先を無しにする場合

```状態
起動  http://main.api.localhost
接続  http://api.localhost -> http://main.api.localhost
```

```console
$ portless-switch api --stopped main
http://api.localhost -> (not set)
$ portless-switch
http://api.localhost -> (not set)
```

## 止める worktree が接続先ではないとき、portless-switch は、接続先を変えない

```console
$ portless-switch api --stopped a
$ portless-switch
http://api.localhost       -> http://main.api.localhost
http://web.toypo.localhost -> (not set)
```

## 引数なしで実行すると、portless-switch は、URL ごとの接続先を一覧に出す

```console
$ portless-switch
http://api.localhost       -> http://main.api.localhost
http://web.toypo.localhost -> (not set)
```

起動中の worktree も接続先も無い場合

```状態
```

```console
$ portless-switch
no names yet: none points anywhere and no worktree is running
```

## 接続先を変えられないとき、portless-switch は、理由を表示し、接続先を元のまま残す

```console
$ portless-switch api gone
portless-switch: gone is not a running worktree of http://api.localhost
(exit 1)
$ portless-switch admin
portless-switch: no running worktree of http://admin.localhost
(exit 1)
$ portless-switch api https://example.com
portless-switch: usage: portless-switch [<name> [<worktree> | <url> | --stopped <worktree>]]
(exit 1)
$ portless-switch api http://localhost:3000/path
portless-switch: usage: portless-switch [<name> [<worktree> | <url> | --stopped <worktree>]]
(exit 1)
$ portless-switch
http://api.localhost       -> http://main.api.localhost
http://web.toypo.localhost -> (not set)
```

接続先を管理する portless が失敗する場合

```状態
故障  portless
```

```console
$ portless-switch api b
portless-switch: portless list failed
(exit 1)
```
