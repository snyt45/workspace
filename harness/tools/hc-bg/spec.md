# hc-bg

プロジェクトの裏で動かし続ける物（開発サーバーなど）を、hc の端末で動かす道具。hc は、端末を裏で動かし続ける別の道具（`hc ls`・`hc kill` など）。
プロジェクトは、打ったフォルダを含む git リポジトリの一番上のフォルダ。git の外なら、打ったフォルダ。
hc-bg は、起動した端末に `hc-bg=<プロジェクトのフォルダ>` の札（`キー=値` の印）を付ける。stop と restart は、この札で hc-bg が起動した端末を見分ける。

例の読み方: `$` の行が打ったコマンド、続く行が画面に出た物。何も出ない行は、成功して何も表示しなかったこと。`(exit 1)` はコマンドが失敗で終わったこと。
例の `hc` は本物ではなく、端末の記録だけを持つ代わりの物。`hc ls --all --table` は、終わった端末も含めて、記録を1行ずつ並べる。列は、番号・名前・状態（live は動いている、finished は終わった）・フォルダ・札・コマンド。フォルダと札のフォルダは、例を動かす一時フォルダの下を省いて書く。
`$PORT` は、成功の状態で答えているサーバーのポート番号。`HC_BG_WAIT_SECONDS=1` は、待つ秒数を1秒にする指定。

どの例も、プロジェクト `shop`（git リポジトリ。中に `apps/web` がある）の中から打ち始める。ほかに、別の git リポジトリ `other` と、git ではない `plain` がある。

## start すると、hc-bg は、打ったフォルダでコマンドを動かす端末を、プロジェクトの札付きで起動する

```console
$ hc-bg start web yarn start
web
$ cd apps/web && hc-bg start vite vite
vite
$ hc ls --all --table
ADDRESS  NAME  STATE  FOLDER         LABELS      COMMAND
t9       web   live   shop           hc-bg=shop  yarn start
t10      vite  live   shop/apps/web  hc-bg=shop  vite
```

## git の外で start すると、hc-bg は、打ったフォルダをプロジェクトにして端末を起動する

```console
$ cd ../plain && hc-bg start web yarn
web
$ hc ls --all --table
ADDRESS  NAME  STATE  FOLDER  LABELS       COMMAND
t9       web   live   plain   hc-bg=plain  yarn
```

## stop すると、hc-bg は、プロジェクトで start した端末を止め、終わった物も含めて記録から消す

```console
$ hc-bg start web yarn
web
$ hc-bg start worker yarn jobs
worker
$ hc kill worker
$ cd ../other && hc-bg start api rails s
api
$ hc-bg stop
$ hc ls --all --table
ADDRESS  NAME  STATE  FOLDER  LABELS       COMMAND
t11      api   live   other   hc-bg=other  rails s
```

## restart すると、hc-bg は、どのフォルダで打っても、動いている端末を止めて同じコマンド・場所・札で起動し直す

```console
$ cd apps/web && hc-bg start web sh -c 'echo it works'
web
$ cd ../other && hc-bg restart web
web
$ hc ls --all --table
ADDRESS  NAME  STATE     FOLDER         LABELS      COMMAND
t9       web   finished  shop/apps/web  hc-bg=shop  sh -c 'echo it works'
t10      web   live      shop/apps/web  hc-bg=shop  sh -c 'echo it works'
```

## 同じ名前の端末が複数あるとき、restart すると、hc-bg は、いちばん新しく start した端末の通りに起動し直す

```console
$ hc-bg start web yarn start
web
$ hc kill web
$ hc-bg start web yarn dev
web
$ hc kill web
$ hc-bg restart web
web
$ hc ls --all --table
ADDRESS  NAME  STATE     FOLDER  LABELS      COMMAND
t9       web   finished  shop    hc-bg=shop  yarn start
t10      web   finished  shop    hc-bg=shop  yarn dev
t11      web   live      shop    hc-bg=shop  yarn dev
```

## restart すると、hc-bg は、起動し直す端末に、hc-bg の札だけを付ける

```console
$ hc-bg start web yarn
web
$ hc label web wt=old
$ hc-bg restart web
web
$ hc ls --all --table
ADDRESS  NAME  STATE     FOLDER  LABELS             COMMAND
t9       web   finished  shop    hc-bg=shop,wt=old  yarn
t10      web   live      shop    hc-bg=shop         yarn
```

## hc-bg が start していない端末を restart すると、hc-bg は、何もせず理由を表示して失敗する

```console
$ hc run --bg --name web --label wt=old -- yarn
$ hc-bg restart web
hc-bg: nothing to restart: hc has no record of a terminal named web that hc-bg started
(exit 1)
$ hc ls --all --table
ADDRESS  NAME  STATE  FOLDER  LABELS  COMMAND
t9       web   live   shop    wt=old  yarn
```

## wait で渡した URL が成功の状態で答えるとき、hc-bg は、何も表示せずに終わる

```console
$ hc-bg wait web http://127.0.0.1:$PORT/
```

## HC_BG_WAIT_SECONDS 秒（無ければ90秒）のうちに URL が答えないとき、hc-bg は、端末の最後の出力を表示して失敗する

端末 web の画面に `Failed to start proxy.` が出ている場合

```状態
画面  web  Failed to start proxy.
```

```console
$ hc-bg start web yarn
web
$ HC_BG_WAIT_SECONDS=1 hc-bg wait web http://127.0.0.1:9/
hc-bg: no answer at http://127.0.0.1:9/. last output of its terminal (web):
Failed to start proxy.
(exit 1)
```

## hc が失敗したとき、hc-bg は、失敗した hc の操作を表示して、失敗で終わる

hc が動かない場合

```状態
故障  hc
```

```console
$ hc-bg start web yarn
hc-bg: hc run failed
(exit 1)
```

## 引数が足りない・知らない操作のとき、hc-bg は、使い方の1行を表示して失敗する

```console
$ hc-bg start web
hc-bg: usage: hc-bg start <name> <command>...
(exit 1)
$ hc-bg wait web
hc-bg: usage: hc-bg wait <name> <url>
(exit 1)
$ hc-bg restart
hc-bg: usage: hc-bg restart <name>
(exit 1)
$ hc-bg nonsense
hc-bg: usage: hc-bg start|wait|restart|stop ... (hc-bg --help)
(exit 1)
```
