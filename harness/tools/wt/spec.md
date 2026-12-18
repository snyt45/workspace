# wt

wt は、作業ごとの worktree（同じ git リポジトリの、別の作業フォルダ）を作り、消し、中で動かすサーバーを起動・停止する道具。
1つの作業を、1つの worktree と1つのブランチで行う。もとのフォルダを「main」と呼ぶ。worktree は、main の隣の `worktrees/<リポジトリ名>/` に、ブランチ名から作ったフォルダ名で作る（`feat/x` は `feat-x`）。

サーバーの起動と停止の手順は、main に置く `.wt.sh` に、関数で書く。

- `wt_prepare`: worktree を作った直後に1回
- `wt_start`: サーバーを起動する。`wt_stop`: 停止する
- `wt_cleanup`: worktree を消す前に、`wt_prepare` が外に作った物を片付ける

wt は、関数を worktree のフォルダの中で動かし、出力を画面に出さず、worktree の git フォルダの `wt.log` に書く。`.wt.sh` や関数が無ければ飛ばす。
`wt info キー=値` は、worktree に情報（URL やポート）を足す。足した情報は、new・start・ls が出す JSON に入る。`localhost:<ポート>` と書いたポートは、ls が待ち受けているかを調べる。

例の読み方: `$` の行が打ったコマンド、続く行が画面に出た物。`(exit 1)` はコマンドが失敗で終わったこと。
`2>/dev/null` は、進み具合（標準エラー出力）を省いて、JSON だけを見せる。`<場所>` は、毎回変わる試験用の一時フォルダ。`<hash>` は、毎回変わるコミットの番号。
`zsh-wt '<コマンド>'` は、zsh の関数 `wt` を読み込んで打つ。`herdr-calls` は、herdr に渡した命令を並べる。

どの例も、次の状態から始める。main は `<場所>/repo` で、`first` というコミットが1つあり、herdr の外にいる。`.wt.sh` は無い。

```状態
```

## worktree を作ると、wt は、ブランチ・フォルダ・ログの場所を JSON で出す

```console
$ wt new feat/x 2>/dev/null
{
  "branch": "feat/x",
  "path": "<場所>/worktrees/repo/feat-x",
  "wt_log": "<場所>/repo/.git/worktrees/feat-x/wt.log"
}
```


## new と rm のとき、wt は、進み具合を標準エラー出力に出し、.wt.sh の出力は画面に出さない

`.wt.sh` が、`wt_prepare` で `installing` と出力する場合

```状態
レシピ  wt_prepare() { echo installing; }
```

```console
$ wt new feat/x
wt: creating worktree: <場所>/worktrees/repo/feat-x
Preparing worktree (new branch 'feat/x')
HEAD is now at <hash> first
wt: running wt_prepare (log: <場所>/repo/.git/worktrees/feat-x/wt.log)
wt: running wt_start (log: <場所>/repo/.git/worktrees/feat-x/wt.log)
{
  "branch": "feat/x",
  "path": "<場所>/worktrees/repo/feat-x",
  "wt_log": "<場所>/repo/.git/worktrees/feat-x/wt.log"
}
$ wt rm feat/x
wt: running wt_stop (log: <場所>/repo/.git/worktrees/feat-x/wt.log)
wt: running wt_cleanup (log: <場所>/repo/.git/worktrees/feat-x/wt.log)
wt: removing worktree: <場所>/worktrees/repo/feat-x
Deleted branch feat/x (was <hash>).
```


## wt_prepare が wt info で足した値を、wt は、new の JSON と ls に出す

`wt_prepare` が URL を足す場合

```状態
レシピ  wt_prepare() { wt info url=http://localhost:3000; }
```

```console
$ wt new feat/x 2>/dev/null
{
  "branch": "feat/x",
  "path": "<場所>/worktrees/repo/feat-x",
  "wt_log": "<場所>/repo/.git/worktrees/feat-x/wt.log",
  "url": "http://localhost:3000"
}
$ wt ls | grep url
    "url": "http://localhost:3000",
```


## main で start すると、wt は、main の情報も JSON に出し、ls にも出す

`wt_start` が URL を足す場合

```状態
レシピ  wt_start() { wt info url=http://api.localhost; }
```

```console
$ wt start
wt: running wt_start (log: <場所>/repo/.git/wt.log)
{
  "branch": "main",
  "path": "<場所>/repo",
  "main": true,
  "wt_log": "<場所>/repo/.git/wt.log",
  "url": "http://api.localhost"
}
$ wt ls | grep url
    "url": "http://api.localhost"
```


## name を打つと、wt は、今の worktree の名前を、URL に使える形で出す

```console
$ wt name
main
$ wt new feat/Foo_bar 2>/dev/null > /dev/null
$ mkdir "$(wt path feat/Foo_bar)/sub"
$ cd "$(wt path feat/Foo_bar)/sub" && wt name
feat-foo-bar
$ wt new feat/a-very-long-branch-name-for-names 2>/dev/null > /dev/null
$ cd "$(wt path feat/a-very-long-branch-name-for-names)" && wt name
feat-a-very-long-branch-
```


## copy-from-main を打つと、wt は、main の物を worktree の同じ場所へ写し、無い物は飛ばして知らせる

main に、追跡している `.claude/tracked` と、追跡していない `.env` などがあり、`wt_prepare` が写す場合

```状態
コミット済み  .claude/tracked
未追跡  .env
未追跡  apps/web/.env.local
未追跡  vendor/lib/a
未追跡  .claude/local
レシピ  wt_prepare() { wt copy-from-main .env apps/web/.env.local vendor .claude no-such-file; }
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ cd "$(wt path feat/x)" && find . -type f -not -name .git | sort
./.claude/local
./.claude/tracked
./.env
./apps/web/.env.local
./vendor/lib/a
$ cd "$(wt path feat/x)" && cat "$(git rev-parse --absolute-git-dir)/wt.log"
wt: skipped no-such-file: not in the main checkout
```


## main で copy-from-main を打つと、wt は、断る

```console
$ wt copy-from-main .env
wt: run this inside a worktree other than the main checkout
(exit 1)
```


## PATH に wt と hc-bg の置き場が無くても、wt は、.wt.sh の中でどちらも呼べるようにする

`wt_prepare` が、見つかった wt と hc-bg の場所を足す場合

```状態
レシピ  wt_prepare() { wt info "found=$(command -v wt) $(command -v hc-bg)"; }
```

```console
$ env PATH=/usr/bin:/bin "$(command -v wt)" new feat/x 2>/dev/null | grep found
  "found": "<場所>/bin/wt <場所>/bin/hc-bg"
```


## new と rm のとき、wt は、new で wt_prepare と wt_start を、rm で wt_stop と wt_cleanup を順に呼ぶ

`.wt.sh` が、4つの関数で、呼ばれた関数と worktree の名前を `ran.log` に足す場合

```状態
レシピ  wt_prepare() { echo "wt_prepare $(wt name)" >> "$(wt main)/ran.log"; }
レシピ  wt_start() { echo "wt_start $(wt name)" >> "$(wt main)/ran.log"; }
レシピ  wt_stop() { echo "wt_stop $(wt name)" >> "$(wt main)/ran.log"; }
レシピ  wt_cleanup() { echo "wt_cleanup $(wt name)" >> "$(wt main)/ran.log"; }
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ cat ran.log
wt_prepare feat-x
wt_start feat-x
$ rm ran.log
$ wt rm feat/x 2>/dev/null
$ cat ran.log
wt_stop feat-x
wt_cleanup feat-x
```


## start と stop を打つと、wt は、対応する関数だけを、main でも worktree でも呼ぶ

`.wt.sh` が、4つの関数で、呼ばれた関数と worktree の名前を `ran.log` に足す場合

```状態
レシピ  wt_prepare() { echo "wt_prepare $(wt name)" >> "$(wt main)/ran.log"; }
レシピ  wt_start() { echo "wt_start $(wt name)" >> "$(wt main)/ran.log"; }
レシピ  wt_stop() { echo "wt_stop $(wt name)" >> "$(wt main)/ran.log"; }
レシピ  wt_cleanup() { echo "wt_cleanup $(wt name)" >> "$(wt main)/ran.log"; }
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ rm ran.log
$ wt start 2>/dev/null > /dev/null
$ wt stop main 2>/dev/null
$ cd "$(wt path feat/x)" && wt start feat/x 2>/dev/null > /dev/null && wt stop 2>/dev/null
$ cat ran.log
wt_start main
wt_stop main
wt_start feat-x
wt_stop feat-x
```


## .wt.sh に無い関数を、wt は、飛ばす

`.wt.sh` に `wt_start` しか無い場合

```状態
レシピ  wt_start() { echo "wt_start $(wt name)" >> "$(wt main)/ran.log"; }
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ wt rm feat/x 2>/dev/null
$ cat ran.log
wt_start feat-x
```


## wt_stop を呼ぶとき、wt は、worktree のフォルダの中で動かす

`wt_stop` が、今いるブランチを `ran.log` に足す場合

```状態
レシピ  wt_stop() { git branch --show-current >> "$(wt main)/ran.log"; }
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ wt rm feat/x 2>/dev/null
$ cat ran.log
feat/x
```


## wt_start が失敗したとき、wt は、失敗したと言って止まる

`wt_start` が失敗する場合

```状態
レシピ  wt_start() { return 1; }
```

```console
$ wt start
wt: running wt_start (log: <場所>/repo/.git/wt.log)
wt: wt_start failed. full log: <場所>/repo/.git/wt.log
(exit 1)
```


## wt_prepare が失敗したとき、wt は、new で wt_start を呼ばず、理由を出して止まり、worktree を残す

`wt_prepare` が `boom` と出力して失敗し、`wt_start` は `ran.log` に足す場合

```状態
レシピ  wt_prepare() { echo boom >&2; return 1; }
レシピ  wt_start() { echo started >> "$(wt main)/ran.log"; }
```

```console
$ wt new feat/x
wt: creating worktree: <場所>/worktrees/repo/feat-x
Preparing worktree (new branch 'feat/x')
HEAD is now at <hash> first
wt: running wt_prepare (log: <場所>/repo/.git/worktrees/feat-x/wt.log)
boom
wt: setup failed; the worktree is kept (remove it with: wt rm -f feat/x). full log: <場所>/repo/.git/worktrees/feat-x/wt.log
(exit 1)
$ ls ../worktrees/repo
feat-x
$ test -f ran.log || echo ran.log なし
ran.log なし
```


## wt_stop が失敗したとき、wt は、rm で wt_cleanup を呼ばずに止まる。-f なら呼ぶ

`wt_stop` が失敗し、`wt_cleanup` は `ran.log` に足す場合

```状態
レシピ  wt_stop() { return 1; }
レシピ  wt_cleanup() { echo cleaned >> "$(wt main)/ran.log"; }
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ wt rm feat/x
wt: running wt_stop (log: <場所>/repo/.git/worktrees/feat-x/wt.log)
wt: wt_stop failed; the worktree is kept (remove it anyway with: wt rm -f feat/x). full log: <場所>/repo/.git/worktrees/feat-x/wt.log
(exit 1)
$ test -f ran.log; echo $?
1
$ wt rm -f feat/x 2>/dev/null
$ cat ran.log
cleaned
```


## ブランチか worktree のフォルダ名がぶつかるとき、wt は、new で何も作らずに止まる

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ wt new feat/x
wt: branch feat/x already has a worktree: <場所>/worktrees/repo/feat-x
(exit 1)
$ wt new feat-x
wt: <場所>/worktrees/repo/feat-x already exists (a leftover folder, or another branch with the same folder name as feat-x)
(exit 1)
$ git branch --list feat-x
```


## 知らないブランチを渡すと、wt は、start・stop・rm・path を止める

```console
$ wt start nope
wt: no worktree for branch nope (list them with: wt ls)
(exit 1)
$ wt stop nope
wt: no worktree for branch nope (list them with: wt ls)
(exit 1)
$ wt rm nope
wt: no worktree for branch nope
(exit 1)
$ wt path nope
wt: no worktree for branch nope (list them with: wt ls)
(exit 1)
```


## git のリポジトリの外で打つと、wt は、止まる

```console
$ cd .. && wt ls
wt: run this inside a git repository
(exit 1)
```


## 引数が違うとき、wt は、使い方を1行出して止まる

```console
$ wt new
wt: usage: wt new <branch>
(exit 1)
$ wt new a b
wt: usage: wt new <branch>
(exit 1)
$ wt rm
wt: usage: wt rm [-f] <branch>
(exit 1)
$ wt rm --help
wt: usage: wt rm [-f] <branch>
(exit 1)
$ wt free-port x
wt: usage: wt free-port <port>
(exit 1)
$ wt info url
wt: usage: wt info <key>=<value>...
(exit 1)
$ wt ls extra
wt: usage: wt ls
(exit 1)
$ wt nonsense
wt: usage: wt new|rm|start|stop|ls|path|copy-from-main|info|main|name|free-port ... (see wt --help)
(exit 1)
```


## ls を打つと、wt は、main を先頭に、worktree を並べて出す

```console
$ wt ls
[
  {
    "branch": "main",
    "path": "<場所>/repo",
    "main": true,
    "wt_log": "<場所>/repo/.git/wt.log"
  }
]
$ wt new feat/x 2>/dev/null > /dev/null
$ cd "$(wt path feat/x)" && wt ls | grep branch
    "branch": "main",
    "branch": "feat/x",
```


## path を打つと、wt は、ブランチのフォルダを出す。main で開いているブランチは main のフォルダを出す

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ wt path feat/x
<場所>/worktrees/repo/feat-x
$ wt path main
<場所>/repo
```


## info のポートが全部待ち受けていれば、wt は、ls に running を出し、一部なら partial を出す

ポート 42310 は待ち受けていて、42311 は待ち受けていない場合

```状態
待ち受け中  localhost:42310
```

```console
$ wt info local=http://localhost:42310
$ wt ls | grep state
    "state": "running"
$ wt info redis=localhost:42311
$ wt ls | grep -A2 state
    "state": "partial",
    "down": [
      "redis=localhost:42311"
```


## info のポートがどれも待ち受けていなければ、wt は、ls に stopped を出し、無ければ state を出さない

```console
$ wt ls | grep state || echo state なし
state なし
$ wt info local=http://localhost:42311
$ wt ls | grep state
    "state": "stopped"
```


## free-port を打つと、wt は、ほかの worktree の info と待ち受け中のポートを飛ばし、自分のは飛ばさない

`wt_prepare` が 42100 と 42101 を足し、42103 は待ち受けている場合

```状態
レシピ  wt_prepare() { wt info local=http://localhost:42100 db=localhost:42101; }
待ち受け中  localhost:42103
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ wt free-port 42100
42102
$ cd "$(wt path feat/x)" && wt free-port 42100
42100
$ wt free-port 42103
42104
```


## origin の既定ブランチと手元の同名のブランチは、進んでいる方から、wt は、new を始める

手元の main と origin の main が同じ所にある場合

```状態
origin  main を push 済み
```

```console
$ git commit -q --allow-empty -m 'local only'
$ wt new feat/x 2>/dev/null > /dev/null
$ git -C "$(wt path feat/x)" log -1 --format=%s
local only
```

```console
$ git commit -q --allow-empty -m 'on origin'
$ git push -q origin main
$ git reset -q --hard HEAD~1
$ wt new feat/x 2>/dev/null > /dev/null
$ git -C "$(wt path feat/x)" log -1 --format=%s
on origin
```

```console
$ git commit -q --allow-empty -m 'on origin'
$ git push -q origin main
$ git reset -q --hard HEAD~1
$ git commit -q --allow-empty -m 'local only'
$ wt new feat/x 2>&1 > /dev/null | grep each
wt: main and origin/main each have commits the other lacks: starting from origin/main
$ git -C "$(wt path feat/x)" log -1 --format=%s
on origin
```

```console
$ git checkout -q -b other
$ git branch -q -D main
$ wt new feat/x 2>/dev/null > /dev/null
$ git -C "$(wt path feat/x)" log -1 --format=%s
first
```

## 失う物が無いとき、wt は、rm で worktree とブランチを消す

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ wt rm feat/x 2>/dev/null
$ ls ../worktrees/repo
$ git branch --list feat/x
```

## ほかに無いコミットがあるとき、wt は、rm でブランチを残して知らせる

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ git -C "$(wt path feat/x)" commit -q --allow-empty -m 'only here'
$ wt rm feat/x
wt: removing worktree: <場所>/worktrees/repo/feat-x
wt: kept branch feat/x: it has commits that exist nowhere else (delete it with: git branch -D feat/x)
$ git branch --list feat/x
  feat/x
```

## 未コミットの変更があるとき、wt は、rm で止まる。-f なら消す

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ touch "$(wt path feat/x)/dirty.txt"
$ wt rm feat/x
wt: there are uncommitted changes; to discard them and remove: wt rm -f feat/x
(exit 1)
$ wt rm -f feat/x 2>/dev/null
$ ls ../worktrees/repo
```

## main のブランチを渡すと、wt は、rm で断る

```console
$ wt rm -f main
wt: no worktree for branch main
(exit 1)
$ ls -d .git
.git
```

## herdr の中で new すると、wt は、フォーカスを動かさずに space を開き、JSON だけを出す

herdr に、3つの space がある場合

```状態
herdr の space  sp-task  worktrees/repo/feat-x
herdr の space  sp-main  repo
herdr の space  sp-remote  worktrees/repo/feat-x  別のマシン
```

```console
$ HC_TERMINAL_ID=t1 wt new feat/x 2>/dev/null
{
  "branch": "feat/x",
  "path": "<場所>/worktrees/repo/feat-x",
  "wt_log": "<場所>/repo/.git/worktrees/feat-x/wt.log"
}
$ herdr-calls
do space.new --name feat/x --folder <場所>/worktrees/repo/feat-x --focus false
```

## herdr の中で rm すると、wt は、消す worktree の space だけを閉じる

herdr に、3つの space がある場合

```状態
herdr の space  sp-task  worktrees/repo/feat-x
herdr の space  sp-main  repo
herdr の space  sp-remote  worktrees/repo/feat-x  別のマシン
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ HC_TERMINAL_ID=t1 wt rm feat/x 2>/dev/null
$ herdr-calls
do space.close --id sp-task --confirmed true
```

## herdr の中で rm が失敗したとき、wt は、space を閉じない

herdr に、3つの space がある場合

```状態
herdr の space  sp-task  worktrees/repo/feat-x
herdr の space  sp-main  repo
herdr の space  sp-remote  worktrees/repo/feat-x  別のマシン
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ touch "$(wt path feat/x)/dirty.txt"
$ HC_TERMINAL_ID=t1 wt rm feat/x 2>/dev/null
(exit 1)
$ herdr-calls
```

## herdr の中でなければ、wt は、space に触らない

herdr に、3つの space がある場合

```状態
herdr の space  sp-task  worktrees/repo/feat-x
herdr の space  sp-main  repo
herdr の space  sp-remote  worktrees/repo/feat-x  別のマシン
```

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ wt rm feat/x 2>/dev/null
$ herdr-calls
```

```console
$ HC_TERMINAL_ID=t1 env PATH=/usr/bin:/bin "$(command -v wt)" new feat/x 2>/dev/null > /dev/null
$ herdr-calls
```

## zsh の wt 関数から new したとき、wt は、herdr の中でも space を開き、JSON だけを出す

herdr に、3つの space がある場合

```状態
herdr の space  sp-task  worktrees/repo/feat-x
herdr の space  sp-main  repo
herdr の space  sp-remote  worktrees/repo/feat-x  別のマシン
```

```console
$ HC_TERMINAL_ID=t1 zsh-wt 'wt new feat/x' 2>/dev/null
{
  "branch": "feat/x",
  "path": "<場所>/worktrees/repo/feat-x",
  "wt_log": "<場所>/repo/.git/worktrees/feat-x/wt.log"
}
$ herdr-calls
do space.new --name feat/x --folder <場所>/worktrees/repo/feat-x --focus false
```

## zsh の wt 関数から rm したとき、wt は、いた worktree が消えたら main に移す

```console
$ wt new feat/x 2>/dev/null > /dev/null
$ wt new feat/x-2 2>/dev/null > /dev/null
$ zsh-wt 'cd "$(wt path feat/x-2)" && wt rm -f feat/x 2>/dev/null; echo $?; pwd'
0
<場所>/worktrees/repo/feat-x-2
$ touch "$(wt path feat/x-2)/dirty.txt"
$ zsh-wt 'cd "$(wt path feat/x-2)" && wt rm feat/x-2 2>/dev/null; echo $?; pwd'
1
<場所>/worktrees/repo/feat-x-2
$ zsh-wt 'cd "$(wt path feat/x-2)" && wt rm -f feat/x-2 2>/dev/null; echo $?; pwd'
0
<場所>/repo
```
