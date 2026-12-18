# peek-agent

別の space で動いている claude の端末を、いまのペインに映す道具。端末は hc が動かしている。
peek-agent は、claude の端末を一覧に出し、選ばれた端末へ `hc attach` で入る。入ると、打った字は端末に届く。`-o` なら見るだけで、字は届かない。
space は、端末がいる作業場所の名前（リポジトリのフォルダ名など）。端末の場所は `<space> / <タブ名>` で、タブ名が `lead` ならリード、`workers` で始まれば作業者。
端末の名前は、札の name があればそれ、無ければ hc の名前。

例の読み方: `$` の行が打ったコマンド、続く行が画面に出た物。`(exit 1)` はコマンドが失敗で終わったこと。
一覧は fzf で出る。1行目が見出し、`/ ` に続く字が人が打った絞り込み（`/ (Esc)` は何も選ばずに閉じたこと）、`>` が選んでいる行、`── 名前 · space ──` の下が選んでいる端末の画面の終わり（3行まで）、最後が操作の案内。
例の `hc attach` と `nvim` は本物ではなく、受け取った引数と読む文字を画面に出すだけ。`--history 3000` は、入る前の3000行までさかのぼって読めること。
`HC_TERMINAL_ID` は、いまのペインの端末の番号。`hc label <番号> peek.origin=t1` はその端末に札を付け、`peek.origin=` のように値が空なら札を消す。

状態の `端末` の行は、番号・種類・場所・札の名前・状態・題を並べる。`終わり` の行は、終わった端末が何分前に何をして終わったか。`画面` の行は、端末の画面の1行（`|` の右が中身）。

どの例も、次の状態から始める。

```状態
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
端末  t2  claude-code  場所=app / workers app  札=fizz  状態=working  題=作業
```

## 名前なしで打つと、peek-agent は、一覧で選んだ端末へ、さかのぼれる行数を付けて attach する

```console
$ peek-agent
state    since  name    role    space  what
/ fizz
  done       wren    lead    app  リード
> working      fizz  worker  app  作業
── fizz · app ──
Enter attach   Ctrl+/ screen   Esc cancel
hc attach --history 3000 t2
```

## 一覧で何も選ばずに閉じると、peek-agent は、何も映さずに失敗で終わる

```console
$ peek-agent
state    since  name    role    space  what
/ (Esc)
> done       wren    lead    app  リード
  working      fizz  worker  app  作業
── wren · app ──
Enter attach   Ctrl+/ screen   Esc cancel
(exit 1)
```

## 一覧に、peek-agent は、動いている claude の端末だけを、いまのペインの端末を除いて出す

シェル（zsh）・裏の端末（env）・終わった端末・いまのペインの端末 t2 がある場合

```状態
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
端末  t2  claude-code  場所=app / workers app  札=fizz  状態=working  題=作業
端末  t3  zsh  場所=app / 1
端末  t4  claude-code  場所=app / lead  札=moss  終了=はい
端末  t6  env  名前=feat-rails
```

```console
$ HC_TERMINAL_ID=t2 peek-agent
state  since  name  role  space  what
/ (Esc)
> done    wren  lead  app  リード
── wren · app ──
Enter attach   Ctrl+/ screen   Esc cancel
(exit 1)
```

## 見られる端末が無いとき、peek-agent は、理由を表示して失敗する

シェルしか動いていない場合

```状態
端末  t3  zsh  場所=app / 1
```

```console
$ peek-agent
peek-agent: no live terminal to look at
(exit 1)
```

## 名前か番号を渡すと、peek-agent は、一覧を出さずに、渡された claude の端末へ attach する

名前が wren と fizz の端末のほかに、hc の名前だけが main-api の claude の端末と、シェルと、裏の端末がある場合

```状態
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
端末  t2  claude-code  場所=app / workers app  札=fizz  状態=working  題=作業
端末  t3  zsh  場所=app / 1
端末  t5  claude-code  名前=main-api
端末  t6  env  名前=feat-rails
```

```console
$ peek-agent wren
hc attach --history 3000 t1
$ peek-agent t2
hc attach --history 3000 t2
$ peek-agent main-api
hc attach --history 3000 t5
```

## claude の端末ではない名前や番号を渡すと、peek-agent は、見つからないと表示して失敗する

```console
$ peek-agent t3
peek-agent: no live terminal called t3
(exit 1)
$ peek-agent feat-rails
peek-agent: no live terminal called feat-rails
(exit 1)
$ peek-agent nobody
peek-agent: no live terminal called nobody
(exit 1)
```

## 一覧で、peek-agent は、リードを先頭に、同じ space の作業者をすぐ下に字下げして並べる

hc がリードより先に作業者を返し、リードのいない space の作業者もいる場合

```状態
端末  t2  claude-code  場所=app / workers app  札=fizz  状態=working  題=作業
端末  t8  claude-code  場所=web / workers web  札=kai  状態=working  題=web の作業
端末  t9  claude-code  場所=docs / workers docs  札=pip  状態=working  題=リード不在
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
端末  t7  claude-code  場所=web / lead  札=moss  状態=done  題=別のリード
```

```console
$ peek-agent
state    since  name    role    space  what
/ (Esc)
> done       wren    lead    app   リード
  working      fizz  worker  app   作業
  done       moss    lead    web   別のリード
  working      kai   worker  web   web の作業
  working      pip   worker  docs  リード不在
── wren · app ──
Enter attach   Ctrl+/ screen   Esc cancel
(exit 1)
```

## 一覧で、peek-agent は、状態が変わってからの経過と、終わった端末には何をして終わったかを出す

テストを足して5分前に終わった端末 t1 がある場合

```状態
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
端末  t2  claude-code  場所=app / workers app  札=fizz  状態=working  題=作業
終わり  t1  5分前  テストを足した
```

```console
$ peek-agent
state    since  name    role    space  what
/ (Esc)
> done     5m  wren    lead    app  テストを足した
  working        fizz  worker  app  作業
── wren · app ──
Enter attach   Ctrl+/ screen   Esc cancel
(exit 1)
```

## 一覧で選んでいる端末の画面の終わりを、peek-agent は、枠の行数だけ、名前と space の見出しを付けて出す

端末 t1 の画面が5行ある場合

```状態
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
画面  t1  |行1
画面  t1  |行2
画面  t1  |行3
画面  t1  |行4
画面  t1  |行5
```

```console
$ peek-agent
state  since  name  role  space  what
/ (Esc)
> done    wren  lead  app  リード
── wren · app ──
行3
行4
行5
Enter attach   Ctrl+/ screen   Esc cancel
(exit 1)
```

## 画面の終わりに入力欄があるとき、peek-agent は、入力欄から下を除いて出す

端末 t1 の画面の終わりに、罫線に挟まれた入力欄とステータス行がある場合

```状態
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
画面  t1  |発言1
画面  t1  |最後の発言
画面  t1  |
画面  t1  |────────────────────
画面  t1  |❯ 次の指示
画面  t1  |────────────────────
画面  t1  |  ⏵⏵ auto mode
画面  t1  |[hc] only its screen
```

```console
$ peek-agent
state  since  name  role  space  what
/ (Esc)
> done    wren  lead  app  リード
── wren · app ──
発言1
最後の発言
Enter attach   Ctrl+/ screen   Esc cancel
(exit 1)
```

## 入力欄が無いとき、peek-agent は、選択肢の ❯ の行を除かず、終わりの空行だけ除く

端末 t1 の画面が選択肢で、空行で終わる場合

```状態
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
画面  t1  |実行しますか
画面  t1  |❯ 1. はい
画面  t1  |  2. いいえ
画面  t1  |
画面  t1  |
```

```console
$ peek-agent
state  since  name  role  space  what
/ (Esc)
> done    wren  lead  app  リード
── wren · app ──
実行しますか
❯ 1. はい
  2. いいえ
Enter attach   Ctrl+/ screen   Esc cancel
(exit 1)
```

## -o を付けると、peek-agent は、見るだけ（--observe）で attach する

```console
$ peek-agent -o wren
hc attach --observe t1
```

## -r を付けると、peek-agent は、端末のさかのぼった出力を、読み取り専用の nvim で開く

端末 t1 の画面に2行ある場合

```状態
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
画面  t1  |line1
画面  t1  |line2
```

```console
$ peek-agent -r wren
nvim -R +normal! G
line1
line2
```

## attach している間だけ、peek-agent は、いまのペインの端末に、映している番号の札 peek.origin を付ける

```console
$ HC_TERMINAL_ID=t9 peek-agent wren
hc label t9 peek.origin=t1
hc attach --history 3000 t1
hc label t9 peek.origin=
$ HC_TERMINAL_ID=t9 peek-agent -o wren
hc label t9 peek.origin=t1
hc attach --observe t1
hc label t9 peek.origin=
```

## -r で読むだけのとき、peek-agent は、いまのペインの端末に札を付けない

端末 t1 の画面に1行ある場合

```状態
端末  t1  claude-code  場所=app / lead  札=wren  状態=done  題=リード
画面  t1  |line1
```

```console
$ HC_TERMINAL_ID=t9 peek-agent -r wren
nvim -R +normal! G
line1
```

## 知らない引数のとき、peek-agent は、使い方の1行を表示して失敗する

```console
$ peek-agent --x
peek-agent: usage: peek-agent [-r | -o] [<name or address>] (peek-agent --help)
(exit 1)
$ peek-agent -r -o
peek-agent: usage: peek-agent [-r | -o] [<name or address>] (peek-agent --help)
(exit 1)
$ peek-agent a b
peek-agent: usage: peek-agent [-r | -o] [<name or address>] (peek-agent --help)
(exit 1)
```

## hc が失敗したとき、peek-agent は、失敗した hc の操作を表示して失敗する

hc が動かない場合

```状態
故障  hc
```

```console
$ peek-agent
peek-agent: hc ls failed
(exit 1)
```

## --help を付けると、peek-agent は、使い方と抜け方を表示する

```console
$ peek-agent --help
peek-agent - look at an hc terminal from this pane, without touching it
usage: peek-agent [-r | -o] [<name or address>]
  peek-agent      attach to the terminal (you can type; its size follows this pane;
                  3000 lines from before you joined can be scrolled back)
  peek-agent -o   attach watch-only (hc attach --observe): nothing you type reaches it, its size does not change
  peek-agent -r   read what it printed so far, in nvim (read-only, at the end, :q to leave)
  peek-agent wren skip fzf: the terminal called wren (its hc name, its label name, or an address like t1pt)
Without a name, fzf lists the live claude terminals (each lead first, its workers under it; this one left out) with the end of each screen as a preview.
Ctrl+\ leaves an attached terminal (Ctrl+¥ on a JIS keyboard); it keeps running.
Closing fzf does nothing.
```
