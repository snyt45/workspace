# start-worker

start-worker は、herdr の中で、作業者の claude を1体立て、名前と「作業者の決まり」を付けて、作業の文を渡す道具。herdr は、端末を並べて見せるアプリ。
作業者は、リードと同じ space の `workers <space の名前>` タブに、ペインで並ぶ。1体目はタブを作り、2体目からは割る（右、次に左右それぞれの下の2×2まで）。1つの space に4体まで。
作業の文は標準入力で渡す。「作業者の決まり」は、start-worker が持ち、作業の文の前に付ける。作業者は、立てる時の `$HC_TERMINAL_ID` の端末（リード）に連絡する。
名前は `pick_name.rb`（キャラクターの名前から、動いている端末の札 `name` に無い物を選ぶ）で引き、ペインの名前（`pane.rename`）と端末の札（`hc label`）の両方に付ける。
作業者が始まるのを待つのは60秒まで（`START_WORKER_WAIT_SECONDS` で変える）。作業が始まる（working）か、1回終わる（done）と、作業の文が届いたとみなす。
タブを作る命令の返事にペインは無い（space・tab・terminal だけ）ので、ペインは herdr-app ls から端末の番号で引く。

例の読み方: `$` の行が打ったコマンド、続く行が画面に出た物（標準エラー出力、標準出力の順）。`(exit 1)` はコマンドが失敗で終わったこと。
例の `herdr-app` と `hc` は本物ではなく、端末の記録だけを持つ代わりの物。`calls` は、変更の命令（`herdr-app do ...`、`hc label ...`、`hc send ...` など）を、打たれた順に並べる。`--argv` の中身は `[launch]` に省く。`launched <端末>` は、作業者の起動コマンドを本物の claude の代わりの物で動かし、始めたフォルダ、claude への引数、作業者の決まりの要点、作業の文を出す（`--full` は決まり全部）。
`state=` の無い端末は入力待ち（idle）。`<場所>` は、毎回変わる試験用の一時フォルダ。

どの例も、次の状態から始める。リード t1（名前 mina）が space `app` の `lead` タブにいて、作業者はいない。作業者の名前の候補は moss だけ、リードの名前の候補は ace だけ。フォルダは `repo` と `worktrees/repo-b`。

```状態
端末  t1  p1  場所=app / lead  札=mina
```

## workers タブが無いとき、start-worker は、タブを作って1体目を立て、作業者に名前を付ける

リードに名前がある場合

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
name: moss
terminal: t9
pane: p9
task: delivered
agent claude (usage 0%)
$ calls
herdr-app do tab.new --space sp-app --name workers app --argv [launch] --focus false
herdr-app do pane.rename --pane p9 --name moss
hc label t9 name=moss
hc label t9 agent=claude
```

## 1体いるとき、start-worker は、1体目の右にペインを割って2体目を立てる

```状態
端末  t1  p1  場所=app / lead  札=mina
端末  t2  p2  場所=app / workers app  札=fizz
名前  worker  fizz  moss
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
name: moss
terminal: t9
pane: p9
task: delivered
agent claude (usage 0%)
$ calls
herdr-app do pane.split --pane p2 --direction right --argv [launch]
herdr-app do pane.rename --pane p9 --name moss
hc label t9 name=moss
hc label t9 agent=claude
```

## 2体いるとき、start-worker は、1体目の下にペインを割って3体目を立てる

```状態
端末  t1  p1  場所=app / lead  札=mina
端末  t2  p2  場所=app / workers app  札=fizz
端末  t3  p3  場所=app / workers app  札=kai
名前  worker  fizz  kai  moss
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
name: moss
terminal: t9
pane: p9
task: delivered
agent claude (usage 0%)
$ calls
herdr-app do pane.split --pane p2 --direction down --argv [launch]
herdr-app do pane.rename --pane p9 --name moss
hc label t9 name=moss
hc label t9 agent=claude
```

## 3体いるとき、start-worker は、2体目の下にペインを割って4体目を立てる

```状態
端末  t1  p1  場所=app / lead  札=mina
端末  t2  p2  場所=app / workers app  札=fizz
端末  t3  p3  場所=app / workers app  札=kai
端末  t4  p4  場所=app / workers app  札=pip
名前  worker  fizz  kai  pip  moss
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
name: moss
terminal: t9
pane: p9
task: delivered
agent claude (usage 0%)
$ calls
herdr-app do pane.split --pane p3 --direction down --argv [launch]
herdr-app do pane.rename --pane p9 --name moss
hc label t9 name=moss
hc label t9 agent=claude
```

## ほかの space の作業者を、start-worker は、数えない

別の space `web` の workers タブに4体いる場合

```状態
端末  t1  p1  場所=app / lead  札=mina
端末  t2  p2  場所=web / workers web  札=a1
端末  t3  p3  場所=web / workers web  札=a2
端末  t4  p4  場所=web / workers web  札=a3
端末  t5  p5  場所=web / workers web  札=a4
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
name: moss
terminal: t9
pane: p9
task: delivered
agent claude (usage 0%)
$ calls
herdr-app do tab.new --space sp-app --name workers app --argv [launch] --focus false
herdr-app do pane.rename --pane p9 --name moss
hc label t9 name=moss
hc label t9 agent=claude
```

## 同じ space に4体いるとき、start-worker は、何も立てずに、いる作業者の名前を出して失敗する

```状態
端末  t1  p1  場所=app / lead  札=mina
端末  t2  p2  場所=app / workers app  札=fizz
端末  t3  p3  場所=app / workers app  札=kai
端末  t4  p4  場所=app / workers app  札=pip
端末  t5  p5  場所=app / workers app  札=bo
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: app already has 4 workers: fizz, kai, pip, bo
(exit 1)
$ calls
```

## リードに名前が無いとき、start-worker は、リードにも名前を付けてから作業者を立てる

```状態
端末  t1  p1  場所=app / lead
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: named the lead ace
name: moss
terminal: t9
pane: p9
task: delivered
agent claude (usage 0%)
$ calls
herdr-app do pane.rename --pane p1 --name ace
hc label t1 name=ace
herdr-app do tab.new --space sp-app --name workers app --argv [launch] --focus false
herdr-app do pane.rename --pane p9 --name moss
hc label t9 name=moss
hc label t9 agent=claude
$ launched t9 | grep あなたは
あなたは作業者です。リードは ace（t1）です。
```

## 作業者を立てるとき、start-worker は、作業者の決まり全部を、リードの名前と番号を入れて、作業の文の前に付ける

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo >/dev/null
$ launched --full t9
cwd: <場所>/repo
claude --permission-mode auto --model sonnet
あなたは作業者です。リードは mina（t1）です。

作業者は、いつも
- 細かい判断は自分で決めて進める
- 計画のファイルは書き換えない
- 計画のレビューの任意の指摘で決まっていない細部は自分で決める
- チェックアウトをほかの作業者と共有している
- 同じファイル・DB を使うテスト・サーバーでぶつかりそうなら、相手と直接調整する
- コミット・push・PR はしない。gate が使えれば gate check まで通し、使えなければ未コミットのまま、報告して止まる
- 渡された作業は、計画のファイル（docs/plans/ の下の .yml）1つ。gate はもう開いている（リードが開く）。計画のファイルを読んでから始める。gate が開いていなければ、自分で開かずにリードに連絡する
- worktree を作らない
- ユーザーの見ている画面（ウィンドウ・タブ・フォーカス）を動かさない

作業者がリードに連絡するとき
- 連絡するのは次の6つだけ。途中経過は送らない
  - 完了の報告
  - 解けない詰まり
  - ユーザーの判断が要ること（~/.claude/skills/lead/SKILL.md の「ユーザーに上げること」）
  - ほかの作業者と直接調整できない時
  - 場所を分けたい時
  - 計画のファイル（title・purpose・spec・scope・design）を直す必要がある時（リードに頼む）
- 完了の前に、自分でテストと動作を確かめる
- 報告の1行目は、何が、終わったか・止まったか・相談かの結論にする
- 終わった時は、見てほしい所（自分で決めた細部、消した物と理由）、確かめたコマンドと結果、気になる点の順に書く
- 止まった時は、指摘かエラーの全文、事実と合うかを確かめた結果、直す案とリードに頼むことの順に書く
- 報告は1行に1件で書き、変えたファイルの一覧と中身の無い節は書かない
- 確かめ用に開いた画面があれば、開いたことと閉じたことも書く

作業者がコマンドを打つとき（ユーザーの確認を少なくするため）
- cd は1コマンドに1回まで。ほかは絶対パスか別のコマンドにする
- rm・mv は、単独の短いコマンドにする
- 一時フォルダは、変数（$S など）でなく完全な絶対パスで書く
- リンクの張り直しは、ln -sfn <実体> <リンク> の1つでする
- ユーザーの見ている space も動かさない。連絡は hc send t1 でする。hc の使い方は hc --skill にある

作業A
```

## --separate を付けると、start-worker は、決まりの共有の行を、渡したフォルダを分けた場所とする行に替える

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker --separate worktrees/repo-b >/dev/null
$ launched t9
cwd: <場所>/worktrees/repo-b
claude --permission-mode auto --model sonnet
あなたは作業者です。リードは mina（t1）です。
- ほかの作業者と分けた場所 <場所>/worktrees/repo-b で作業する
- ユーザーの見ている space も動かさない。連絡は hc send t1 でする。hc の使い方は hc --skill にある
--
作業A
```

## 作業の文に引用符・$・バッククォート・改行があっても、start-worker は、変えずに最初の文にする

```console
$ printf 'it'\''s "q" $HOME `x`\n2行目' | HC_TERMINAL_ID=t1 start-worker repo >/dev/null
$ launched t9
cwd: <場所>/repo
claude --permission-mode auto --model sonnet
あなたは作業者です。リードは mina（t1）です。
- チェックアウトをほかの作業者と共有している
- ユーザーの見ている space も動かさない。連絡は hc send t1 でする。hc の使い方は hc --skill にある
--
it's "q" $HOME `x`
2行目
```

## --model で別名を渡すと、start-worker は、claude を渡された別名で始める

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker --model opus repo >/dev/null
$ launched t9 | grep ^claude
claude --permission-mode auto --model opus
```

## CLAUDE_GO=1 のとき、start-worker は、使用量を読まずに、作業者を cxgo で起動する

```console
$ printf '作業A' | CLAUDE_GO=1 HC_TERMINAL_ID=t1 start-worker repo | tail -1
agent cxgo (CLAUDE_GO=1)
$ launched t9 | grep ^cxgo
cxgo --permission-mode auto --model sonnet
$ calls | tail -1
hc label t9 agent=cxgo
```

## CLAUDE_GO が 1 でないとき、start-worker は、作業者を claude で起動する

```console
$ printf '作業A' | env -u CLAUDE_GO HC_TERMINAL_ID=t1 start-worker repo >/dev/null
$ launched t9 | grep ^claude
claude --permission-mode auto --model sonnet
```

## 使用量が50%未満のとき、start-worker は、作業者を claude で起動する

```状態
端末  t1  p1  場所=app / lead  札=mina
使用量  5h 49% 7d 12%
```

```console
$ printf '作業A' | env -u CLAUDE_GO HC_TERMINAL_ID=t1 start-worker repo | tail -1
agent claude (usage 49%)
```

## 使用量が50%（5h と 7d の高いほう）で作業者が自分だけのとき、start-worker は、1人目を cxgo で起動する

```状態
端末  t1  p1  場所=app / lead  札=mina
使用量  5h 50% 7d 12%
```

```console
$ printf '作業A' | env -u CLAUDE_GO HC_TERMINAL_ID=t1 start-worker repo | tail -1
agent cxgo (usage 50%)
$ launched t9 | grep ^cxgo
cxgo --permission-mode auto --model sonnet
$ calls | tail -1
hc label t9 agent=cxgo
```

## 使用量が70%で3人目を立てるとき、start-worker は、Go が1人なら cxgo で起動して、3人のうち2人を Go にする

```状態
端末  t1  p1  場所=app / lead  札=mina
端末  t2  p2  場所=app / workers app  札=fizz  エージェント=cxgo
端末  t3  p3  場所=app / workers app  札=kai  エージェント=claude
名前  worker  fizz  kai  moss
使用量  5h 12% 7d 70%
```

```console
$ printf '作業A' | env -u CLAUDE_GO HC_TERMINAL_ID=t1 start-worker repo | tail -1
agent cxgo (usage 70%)
```

## 使用量が70%でも Go が目標に届いているとき、start-worker は、claude で起動する

```状態
端末  t1  p1  場所=app / lead  札=mina
端末  t2  p2  場所=app / workers app  札=fizz  エージェント=cxgo
端末  t3  p3  場所=app / workers app  札=kai  エージェント=cxgo
名前  worker  fizz  kai  moss
使用量  5h 12% 7d 70%
```

```console
$ printf '作業A' | env -u CLAUDE_GO HC_TERMINAL_ID=t1 start-worker repo | tail -1
agent claude (usage 70%)
```

## 使用量が90%のとき、start-worker は、同じ space の作業者が全員 Go でも、3人目を cxgo で起動する

```状態
端末  t1  p1  場所=app / lead  札=mina
端末  t2  p2  場所=app / workers app  札=fizz  エージェント=cxgo
端末  t3  p3  場所=app / workers app  札=kai  エージェント=cxgo
名前  worker  fizz  kai  moss
使用量  5h 90% 7d 12%
```

```console
$ printf '作業A' | env -u CLAUDE_GO HC_TERMINAL_ID=t1 start-worker repo | tail -1
agent cxgo (usage 90%)
```

## agent の札を付ける命令が失敗したとき、start-worker は、端末を残して失敗する

```状態
端末  t1  p1  場所=app / lead  札=mina
故障  hc label agent
```

```console
$ printf '作業A' | env -u CLAUDE_GO HC_TERMINAL_ID=t1 start-worker repo
start-worker: could not label t9 (p9) agent=claude. It is left running
(exit 1)
```

## 使用量が読めないとき、start-worker は、理由を1行出して、claude で起動する

```状態
端末  t1  p1  場所=app / lead  札=mina
使用量  読めない
```

```console
$ printf '作業A' | env -u CLAUDE_GO HC_TERMINAL_ID=t1 start-worker repo 2>&1 | grep usage
start-worker: could not read the usage, starting claude: statusline: no status line with a 5h or 7d field on the screen
agent claude (usage unreadable)
```

## --frame を付けると、start-worker は、何も立てずに、作業者の決まりを名前と連絡先を空欄のまま出す

```console
$ start-worker --frame
あなたは作業者です。リードは <名前>（<連絡先>）です。

作業者は、いつも
- 細かい判断は自分で決めて進める
- 計画のファイルは書き換えない
- 計画のレビューの任意の指摘で決まっていない細部は自分で決める
- チェックアウトをほかの作業者と共有している
- 同じファイル・DB を使うテスト・サーバーでぶつかりそうなら、相手と直接調整する
- コミット・push・PR はしない。gate が使えれば gate check まで通し、使えなければ未コミットのまま、報告して止まる
- 渡された作業は、計画のファイル（docs/plans/ の下の .yml）1つ。gate はもう開いている（リードが開く）。計画のファイルを読んでから始める。gate が開いていなければ、自分で開かずにリードに連絡する
- worktree を作らない
- ユーザーの見ている画面（ウィンドウ・タブ・フォーカス）を動かさない

作業者がリードに連絡するとき
- 連絡するのは次の6つだけ。途中経過は送らない
  - 完了の報告
  - 解けない詰まり
  - ユーザーの判断が要ること（~/.claude/skills/lead/SKILL.md の「ユーザーに上げること」）
  - ほかの作業者と直接調整できない時
  - 場所を分けたい時
  - 計画のファイル（title・purpose・spec・scope・design）を直す必要がある時（リードに頼む）
- 完了の前に、自分でテストと動作を確かめる
- 報告の1行目は、何が、終わったか・止まったか・相談かの結論にする
- 終わった時は、見てほしい所（自分で決めた細部、消した物と理由）、確かめたコマンドと結果、気になる点の順に書く
- 止まった時は、指摘かエラーの全文、事実と合うかを確かめた結果、直す案とリードに頼むことの順に書く
- 報告は1行に1件で書き、変えたファイルの一覧と中身の無い節は書かない
- 確かめ用に開いた画面があれば、開いたことと閉じたことも書く

作業者がコマンドを打つとき（ユーザーの確認を少なくするため）
- cd は1コマンドに1回まで。ほかは絶対パスか別のコマンドにする
- rm・mv は、単独の短いコマンドにする
- 一時フォルダは、変数（$S など）でなく完全な絶対パスで書く
- リンクの張り直しは、ln -sfn <実体> <リンク> の1つでする
$ start-worker --frame --separate worktrees/repo-b | grep 分けた場所
- ほかの作業者と分けた場所 <場所>/worktrees/repo-b で作業する
$ calls
```

## 作業者の名前に空きが無いとき、start-worker は、何も立てず何も付けずに失敗する

名前の候補 fizz を、別の space の作業者が使っている場合

```状態
端末  t1  p1  場所=app / lead
端末  t2  p2  場所=web / workers web  札=fizz
名前  worker  fizz
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: no free worker name
(exit 1)
$ calls
```

## リードの名前に空きが無いとき、start-worker は、何も立てず何も付けずに失敗する

名前の候補 zed を、別の space のリードが使っている場合

```状態
端末  t1  p1  場所=app / lead
端末  t2  p2  場所=web / lead  札=zed
名前  lead  zed
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: no free lead name
(exit 1)
$ calls
```

## 確認で止まった作業者を、start-worker は、答えも閉じも送り直しもせず、画面の終わりを出して失敗する

起動した端末が、フォルダの信頼の確認で止まる場合

```状態
端末  t1  p1  場所=app / lead  札=mina
起動の結果  blocked
起動の画面  |Do you trust the files in this folder?
起動の画面  |❯ 1. Yes
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: t9 (p9) is blocked, maybe on a confirmation. Not answered, not closed, not sent again; whether the task arrived is unknown. End of its screen:
Do you trust the files in this folder?
❯ 1. Yes
(exit 1)
$ calls
herdr-app do tab.new --space sp-app --name workers app --argv [launch] --focus false
herdr-app do pane.rename --pane p9 --name moss
hc label t9 name=moss
hc label t9 agent=claude
```

## 待つ秒数のうちに作業が始まらないとき、start-worker は、端末を残して画面の終わりを出し、失敗する

起動した端末が、入力待ちのまま変わらない場合

```状態
端末  t1  p1  場所=app / lead  札=mina
起動の結果  idle
起動の画面  |waiting
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 START_WORKER_WAIT_SECONDS=1 start-worker repo
start-worker: t9 (p9) did not start working within 1 seconds. Not answered, not closed, not sent again; whether the task arrived is unknown. End of its screen:
waiting
(exit 1)
$ calls
herdr-app do tab.new --space sp-app --name workers app --argv [launch] --focus false
herdr-app do pane.rename --pane p9 --name moss
hc label t9 name=moss
hc label t9 agent=claude
```

## 始めてすぐ作業者の端末が終わったとき、start-worker は、画面の終わりを出して失敗する

```状態
端末  t1  p1  場所=app / lead  札=mina
起動の結果  終了
起動の画面  |command not found: claude
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: t9 (p9) ended right after it started. Not answered, not closed, not sent again; whether the task arrived is unknown. End of its screen:
command not found: claude
(exit 1)
```

## 名前付けの片方が失敗したとき、start-worker は、付いた方を出し、端末を残して失敗する

ペインの名前を付ける命令が失敗する場合

```状態
端末  t1  p1  場所=app / lead  札=mina
故障  herdr-app do pane.rename
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: named moss with hc label only (pane.rename failed). t9 (p9) is left running
(exit 1)
$ calls
herdr-app do tab.new --space sp-app --name workers app --argv [launch] --focus false
herdr-app do pane.rename --pane p9 --name moss
hc label t9 name=moss
```

## 端末は立ったのにペインが herdr-app ls に見つからないとき、start-worker は、端末の番号を出し、端末を残して失敗する

タブを作った返事にペインが無く、herdr-app ls にも端末のペインが無い場合

```状態
端末  t1  p1  場所=app / lead  札=mina
故障  herdr-app ls pane
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: started t9, but its pane is not in herdr-app ls. t9 is left running
(exit 1)
$ calls
herdr-app do tab.new --space sp-app --name workers app --argv [launch] --focus false
```

## herdr-app の命令が失敗したとき、start-worker は、失敗した命令と理由を出して失敗する

タブを作る命令が失敗する場合

```状態
端末  t1  p1  場所=app / lead  札=mina
故障  herdr-app do tab.new
```

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: herdr-app do tab.new failed: tab.new failed
(exit 1)
```

## herdr の中でないとき、start-worker は、何も立てずに理由を出して失敗する

```console
$ printf '作業A' | start-worker repo
start-worker: not inside herdr (HC_TERMINAL_ID is not set)
(exit 1)
$ calls
```

## 打った端末が herdr の space に見つからないとき、start-worker は、何も立てずに失敗する

```console
$ printf '作業A' | HC_TERMINAL_ID=t77 start-worker repo
start-worker: terminal t77 is not in any herdr space
(exit 1)
$ calls
```

## フォルダが無いとき、start-worker は、何も立てずに理由を出して失敗する

```console
$ printf '作業A' | HC_TERMINAL_ID=t1 start-worker nowhere
start-worker: no such folder: <場所>/nowhere
(exit 1)
$ calls
```

## 作業の文が空のとき、start-worker は、何も立てずに理由を出して失敗する

```console
$ printf '' | HC_TERMINAL_ID=t1 start-worker repo
start-worker: no task on stdin
(exit 1)
$ calls
```

## 引数が足りない・知らないとき、start-worker は、使い方の1行を表示して失敗する

```console
$ start-worker
start-worker: usage: start-worker [--separate] [--model <alias>] <folder> (start-worker --help)
(exit 1)
$ start-worker --x repo
start-worker: usage: start-worker [--separate] [--model <alias>] <folder> (start-worker --help)
(exit 1)
$ start-worker a b
start-worker: usage: start-worker [--separate] [--model <alias>] <folder> (start-worker --help)
(exit 1)
$ start-worker --frame --separate
start-worker: usage: start-worker [--separate] [--model <alias>] <folder> (start-worker --help)
(exit 1)
```

## --help を付けると、start-worker は、使い方と止まる条件を表示する

```console
$ start-worker --help
start-worker - start one worker claude in this herdr space, with a name and the worker rules
usage: start-worker [--separate] [--model <alias>] <folder>   (the task text on stdin)
       start-worker --frame [--separate] [<folder>]
  <folder>     where the worker works
  --separate   <folder> is the worker's own place, not a checkout shared with other workers
  --model      model alias (default: sonnet)
  --frame      print only the worker rules, <名前>（<連絡先>） left blank, for a sub-agent's request; starts nothing
Only inside herdr-app. The worker joins the tab "workers <space>" of this terminal's space: the 1st makes the tab, the next split it (right, then each side down; 4 at most).
It names the worker (and this terminal, if it has no name), waits up to 60 seconds (START_WORKER_WAIT_SECONDS) for it to start working, and prints name, terminal, pane.
Nothing is started when: not in herdr, no folder, no task, the space has 4 workers, no free name.
When it started but stalled (confirmation, no start in time, ended), it exits 1 with the terminal and the end of its screen; the terminal is left running, nothing is answered or sent again.
```
