# gate

gate は、小さな直し1つぶんを、ユーザーに見せた差分と同じ物だけコミットする道具。
使う順は、`gate start` で直しを開き、ファイルを直し、`gate check` で検査して差分を見せ、`gate ok` でコミットする。開いた直しを「まとまり」と呼ぶ。やめるときは `gate abort` を打つ。

言葉の意味:

- 範囲: 計画の scope に書く、触ってよいファイルの glob の一覧（`app/**` など）。計画の scope を書き換えれば、開いたまま足せる
- 持ち込み: start の時点ですでにあった、範囲の外の、コミットしていない変更。まとまりの対象にしない
- 計画: start に渡す YAML のファイル。`title`・`purpose`（文）と、`scope`・`spec`・`design`（空でない文の配列）の5つのキーを持つ。読み方は tools/lib/plan.rb
- `.gate`: リポジトリの一番上に置く、触った場所に合う検査の表。1行に「glob コマンド」を書き、状態では `検査の表  glob コマンド` と書く
- 仕様: 部品のフォルダに置く `spec.md`。`## ` で始まる行が規則。gate が知っている仕様の形はこれだけで、`spec.md` が無い部品は仕様が無い物として扱う

例の読み方: `$` の行が打ったコマンド、続く行が画面に出た物。`(exit 1)` はコマンドが失敗で終わったこと。
`> /dev/null` は、失敗した check が出す差分の表示を省いて、失敗の理由だけを見せる。
`<hash>` は、毎回変わるコミットの番号の短い形。`検査: <コマンド> (<秒>秒)` の `<秒>` は、毎回変わる検査にかかった時間。`secret-sample` は、秘密情報に見える偽の1行を出す。

どの例も、次の状態から始める。作業フォルダは git のリポジトリで、下のファイルが `first` というメッセージでコミットしてある。
`parts/clock/spec.md` と `parts/old/spec.md` には、規則が2つずつあり、見出しは `規則1`、`規則2`。`規則30` と付けたファイルは、規則が30ある。`parts/legacy/legacy_spec.rb` は、spec.md ではない古い形の仕様。

```状態
コミット済み  app/a.txt
コミット済み  app/b.txt
コミット済み  app/c.txt
コミット済み  doc/readme.txt
コミット済み  parts/clock/clock
コミット済み  parts/clock/spec.md
コミット済み  parts/old/spec.md
コミット済み  parts/legacy/legacy_spec.rb
```

## 計画を渡して start すると、gate は、まとまりを開いて、題と範囲を表示する

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
```

## 範囲に入る部品に spec.md があるとき、gate は、start で、部品ごとに規則の見出しを出す

```console
$ gate start ../clock.yml
開いた: fix: 入力を検証する（範囲: parts/clock/**）
計画: ../clock.yml
仕様 parts/clock/spec.md
  規則1
  規則2
```

## spec.md が無い部品のとき、gate は、start で、規則を出さない

```console
$ gate start ../legacy.yml
開いた: fix: 入力を検証する（範囲: parts/legacy/**）
計画: ../legacy.yml
```

## 親のフォルダにも仕様があるとき、gate は、start で、範囲に入る子の部品の規則だけを出す

親のフォルダ `parts` にも spec.md がある場合

```状態
コミット済み  parts/spec.md
コミット済み  parts/clock/spec.md
```

```console
$ gate start ../clock.yml
開いた: fix: 入力を検証する（範囲: parts/clock/**）
計画: ../clock.yml
仕様 parts/clock/spec.md
  規則1
  規則2
```

## 作業フォルダから消えている spec.md の部品は、gate は、start で、規則を出さない

```状態
コミット済み  parts/clock/spec.md
コミット済み  parts/old/spec.md
```

```console
$ rm parts/clock/spec.md
$ gate start ../parts.yml
開いた: fix: 入力を検証する（範囲: parts/**）
計画: ../parts.yml
仕様 parts/old/spec.md
  規則1
  規則2
```

## 規則が10を超えるとき、gate は、start で、部品ごとの規則の数と見方だけを出す

規則が30ある部品がある場合

```状態
コミット済み  parts/big/spec.md  規則30
コミット済み  parts/clock/spec.md
コミット済み  parts/old/spec.md
コミット済み  parts/legacy/legacy_spec.rb
```

```console
$ gate start ../parts.yml
開いた: fix: 入力を検証する（範囲: parts/**）
計画: ../parts.yml
規則が多いので、数だけ出す（見るには: gate rules <部品のフォルダ>）
  parts/big/spec.md  30
  parts/clock/spec.md  2
  parts/old/spec.md  2
$ gate rules parts/clock
仕様 parts/clock/spec.md
  規則1
  規則2
```

## start の時点で範囲の外にコミットしていない変更があると、gate は、持ち込みとして対象から外す

```console
$ echo memo > doc/readme.txt
$ echo memo > memo.txt
$ git add doc/readme.txt
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
持ち込み（対象外）: doc/readme.txt, memo.txt
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-only --format=
app/a.txt
$ git status --short
M  doc/readme.txt
?? memo.txt
```

## 計画のキーが足りないか形が違うと、gate は、足りないキーを全部出して、開かない

```console
$ printf 'title: 題\npurpose: ""\nscope: app/**\n' > ../plan.yml
$ gate start ../plan.yml
gate: 計画に、足りないキーか形の違うキーがある: purpose、scope、spec、design
(exit 1)
$ printf 'title: [' > ../plan.yml
$ gate start ../plan.yml
gate: 計画に、足りないキーか形の違うキーがある: yaml
(exit 1)
$ gate start ../none.yml
gate: 計画のファイルが無い: ../none.yml
(exit 1)
```

## 計画のファイルのほかを渡すと、gate は、使い方を出して、開かない

```console
$ gate start
gate: usage: gate start <計画のファイル.yml>
(exit 1)
$ gate start ../app.yml --msg x
gate: usage: gate start <計画のファイル.yml>
(exit 1)
$ gate start step 'app/**'
gate: usage: gate start <計画のファイル.yml>
(exit 1)
```

## 計画の scope か design を書き換えると、gate は、check の最初に知らせ、新しい scope を範囲にする

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > doc/readme.txt
$ gate check > /dev/null
NG 範囲外: doc/readme.txt
gate: check が通らない
(exit 1)
$ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\n  - doc/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n' > ../app.yml
$ gate check | head -1
計画のファイルが変わった: <場所>/app.yml（前の check は無効）
```

## 計画の title・purpose・spec を書き換えると、gate は、check を通さず、開き直すように返す

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 別の仕様\ndesign:\n  - 設計\n' > ../app.yml
$ gate check > /dev/null
NG 計画の title・purpose・spec が、開いた時と違う（gate abort で開き直す）
gate: check が通らない
(exit 1)
```

## 検査の表に @review の行があるとき、gate は、start で、計画を review-plan に読ませ、必須の指摘を見つけたら開かない

```状態
コミット済み  app/a.txt
検査の表  @review fake-review
計画のレビュー  {"findings":[{"place":"仕様 1","text":"何を見れば満たしたか分からない","required":true,"reason":"できたかを決められない","evidence":"計画 仕様 1"}]}
```

```console
$ gate start ../app.yml
NG 必須の指摘: F1（仕様 1） 何を見れば満たしたか分からない
gate: 計画のレビューに必須の指摘があるので、開かない
(exit 1)
$ test -e .git/gate.json || echo 開いていない
開いていない
```

## 計画のレビューを実行できないと、gate は、理由を出して開かない

```状態
コミット済み  app/a.txt
検査の表  @review fake-review
計画のレビュー失敗
```

```console
$ gate start ../app.yml
gate: 計画のレビューを実行できない: AI call failed (<場所>/bin/fake-plan-ai): broken
(exit 1)
```

## 不合格が3回になると、gate は、check を断り、開き直しても同じ計画の間は断り続け、title・purpose・spec を変えると数え直す

```状態
コミット済み  app/a.txt
検査の表  @review fake-review
レビュー失敗
```

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null
NG レビューが失敗: broken
gate: check が通らない
(exit 1)
$ gate check
gate: 不合格が3回になった。計画の title・purpose・spec を変えて、gate abort のあと gate start をやり直す
(exit 1)
$ gate abort
閉じた
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ gate check
gate: 不合格が3回になった。計画の title・purpose・spec を変えて、gate abort のあと gate start をやり直す
(exit 1)
$ gate abort
閉じた
$ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 別の仕様\ndesign:\n  - 設計\n' > ../app.yml
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null
NG レビューが失敗: broken
gate: check が通らない
(exit 1)
```

## 範囲の中にコミットしていない変更が start の前からあると、gate は、まとまりの対象に入れる

```console
$ echo early > app/a.txt
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 計画のファイルが start の後に変わったとき、gate は、check の最初に知らせ、前の check を無効にする

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ echo changed > app/a.txt
$ gate check > /dev/null
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丁\n' > ../plan.yml
$ gate ok
gate: 見せた差分と今の差分が違う（gate check をやり直す）
(exit 1)
$ gate check | head -1 | sed 's#/.*/#<場所>/#'
計画のファイルが変わった: <場所>/plan.yml（前の check は無効）
```

## check のあとに .gate が変わったとき、gate は、ok でコミットしない

```console
$ echo changed > app/a.txt
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ gate check > /dev/null
$ echo '# 足した' >> .gate
$ gate ok
gate: 見せた差分と今の差分が違う（gate check をやり直す）
(exit 1)
```

## 検査の表に @review の行があるとき、gate は、自動チェックの後に、行のコマンドを計画と基準と起点を付けて呼ぶ

対象のファイルは環境変数 GATE_FILES、成功した自動チェックのコマンドは GATE_CHECKS で渡す。判定が全部合格なら、check は通る場合

```状態
コミット済み  app/a.txt
検査の表  app/** echo app
検査の表  @review fake-review
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ echo changed > app/a.txt
$ gate check
app
検査: echo app (<秒>秒)
レビュー: fake-review (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ cat ../review.checks
echo app
$ cat ../review.args
--plan <場所>/plan.yml --criteria <場所>/criteria.yml --base <hash>
$ cat ../review.files
app/a.txt
$ gate ok
コミットした: <hash> fix: 入力を検証する
```

## レビューの答えに欠けか不合格があると、gate は、check を通さず、理由を出して不合格に数える

確認項目の欠け、不合格の項目、実在しない根拠、判定の無い指摘、必須の指摘のどれでも、check は通らない場合

```状態
コミット済み  app/a.txt
検査の表  @review fake-review
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ echo changed > app/a.txt
$ printf '%s' '{"findings":[],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[]}' > ../review.json
$ gate check > /dev/null
NG 確認項目が判定に無い: 変更しやすい / 責務が分かれている
gate: check が通らない
(exit 1)
$ printf '%s' '{"findings":[],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":false,"evidence":{"file":"app/a.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[]}' > ../review.json
$ gate check > /dev/null
NG 確認項目が不合格: 価値がある / 目的を満たしている
gate: check が通らない
(exit 1)
$ gate abort
閉じた
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙1\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ printf '%s' '{"findings":[],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/none.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[]}' > ../review.json
$ gate check > /dev/null
NG 確認項目の根拠が確かめられない: 価値がある / 目的を満たしている
gate: check が通らない
(exit 1)
$ printf '%s' '{"findings":[{"id":"F1","by":"first","file":"app/a.txt","line":1,"text":"読めない"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[]}' > ../review.json
$ gate check > /dev/null
NG 指摘に判定が無い: F1（app/a.txt:1）
gate: check が通らない
(exit 1)
$ gate abort
閉じた
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙2\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ printf '%s' '{"findings":[{"id":"F1","by":"first","file":"app/a.txt","line":1,"text":"読めない"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[{"finding":"F1","required":true,"reason":"目的に反する"}]}' > ../review.json
$ gate check > /dev/null
NG 必須の指摘: F1（app/a.txt:1） 読めない（目的に反する）
gate: check が通らない
(exit 1)
$ printf '%s' '{"findings":[{"id":"F1","by":"first","file":"app/a.txt","line":1,"text":"読めない"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[{"finding":"F1","required":false,"reason":"どの項目にも当たらない"}]}' > ../review.json
$ gate check | tail -1
通った。ユーザーに差分を見せて ok をもらう
```

## レビューのコマンドが失敗すると、gate は、check を通さず、不合格に数える

```状態
コミット済み  app/a.txt
検査の表  @review fake-review
レビュー失敗
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ echo changed > app/a.txt
$ gate check > /dev/null
NG レビューが失敗: broken
gate: check が通らない
(exit 1)
```

## 自動チェックが失敗したとき、gate は、レビューを呼ばず、不合格に数えない

```状態
コミット済み  app/a.txt
検査の表  app/** false
検査の表  @review fake-review
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ echo changed > app/a.txt
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null
NG run 失敗: false
gate: check が通らない
(exit 1)
$ test -e ../review.args || echo 呼んでいない
呼んでいない
```

## 範囲の中だけを触ったとき、gate は、check を通して差分を表示する

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ echo new > app/new.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
未追跡: app/new.txt
通った。ユーザーに差分を見せて ok をもらう
```

## 下のフォルダで check を打っても、gate は、先頭で打った時と同じに、.gate の検査を走らせて止める

```状態
コミット済み  app/a.txt
検査の表  app/** false
```

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ cd app && gate check > /dev/null
NG run 失敗: false
gate: check が通らない
(exit 1)
```

## 下のフォルダで check が通ったあと、gate は、先頭で ok を打っても、先頭で check が通ったあと下で ok を打っても、コミットする

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ cd app && gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ printf 'title: "fix: 続き"\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n' > ../next.yml
$ gate start ../next.yml
開いた: fix: 続き（範囲: app/**）
計画: ../next.yml
$ echo again > app/a.txt
$ gate check > /dev/null
$ cd app && gate ok
コミットした: <hash> fix: 続き
```

## 下のフォルダで GATE_CRITERIA に相対パスを渡しても、gate は、打った場所から見た同じファイルを、自分と review の両方で読む

```状態
コミット済み  app/a.txt
検査の表  @review fake-review
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ echo changed > app/a.txt
$ cd app && GATE_CRITERIA=../../criteria.yml gate check | tail -1
通った。ユーザーに差分を見せて ok をもらう
$ cat ../review.args
--plan <場所>/plan.yml --criteria <場所>/criteria.yml --base <hash>
```

## ok でコミットすると、gate は、記録を足し、gate log は、コミットの名前・題・check の回を新しい順に出す

記録が無いうちの gate log は、無いと言って成功で終わる場合

```console
$ gate log
記録は無い
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check > /dev/null
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ gate log
<hash>  fix: 入力を検証する  ✓ PASSED · attempt 1
$ test -f .git/gate/log.jsonl && echo ある
ある
```

## gate log にコミットを渡すと、gate は、check の画面を1回目から順に出し、知らないコミットなら失敗で終わる

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check > /dev/null
$ echo again > app/a.txt
$ gate check > /dev/null
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ gate log $(git rev-parse --short HEAD)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate log 0000000
gate: 記録が無い: 0000000
(exit 1)
```

## 検査のコマンドが出力を出すと、gate は、出力を画面と記録に入れ、gate log が、失敗した check の分も出し直す

```状態
コミット済み  app/a.txt
検査の表  app/** test -f app/fixed || { echo 失敗の中身; exit 1; }
```

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check > /dev/null 2>&1 || true
$ touch app/fixed
$ gate check > /dev/null
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ gate log $(git rev-parse --short HEAD)
失敗の中身
検査: test -f app/fixed || { echo 失敗の中身; exit 1; } (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
NG run 失敗: test -f app/fixed || { echo 失敗の中身; exit 1; }
検査: test -f app/fixed || { echo 失敗の中身; exit 1; } (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
未追跡: app/fixed
通った。ユーザーに差分を見せて ok をもらう
```

## レビューまで進んだ作業を abort すると、gate は、記録に残し、レビューまで進んでいない作業を abort しても、記録に残さない

```状態
コミット済み  app/a.txt
検査の表  @review fake-review
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ echo changed > app/a.txt
$ gate check > /dev/null
$ gate abort
閉じた
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../plan.yml
$ gate abort
閉じた
$ gate log
-------  fix: 入力を検証する  ✗ ABORTED · attempt 1
```

## worktree の下のフォルダで打っても、gate は、worktree の先頭で打った時と同じに動く

```console
$ git worktree add -q ../side -b side
$ cd ../side/app && gate start ../../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../../app.yml
$ echo changed > ../side/app/a.txt
$ cd ../side/app && gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ cd ../side/app && gate ok
コミットした: <hash> fix: 入力を検証する
```

## 仕様を直したとき、gate は、check で、消えた行と足された行を、差分の最初に出す

```console
$ gate start ../parts.yml
開いた: fix: 入力を検証する（範囲: parts/**）
計画: ../parts.yml
仕様 parts/clock/spec.md
  規則1
  規則2
仕様 parts/old/spec.md
  規則1
  規則2
$ echo '## 規則3' >> parts/clock/spec.md
$ printf '# 部品\n\n## 規則1\n\n```console\n$ run 1\n```\n' > parts/old/spec.md
$ gate check
仕様の変更 parts/clock/spec.md
+## 規則3
仕様の変更 parts/old/spec.md
-## 規則2
-```console
-$ run 2
-```
 parts/clock/spec.md | 1 +
 parts/old/spec.md   | 6 ------
 2 files changed, 1 insertion(+), 6 deletions(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 仕様が変わっていないとき、gate は、check で、仕様の変更を出さない

```console
$ gate start ../parts.yml
開いた: fix: 入力を検証する（範囲: parts/**）
計画: ../parts.yml
仕様 parts/clock/spec.md
  規則1
  規則2
仕様 parts/old/spec.md
  規則1
  規則2
$ echo changed > parts/clock/clock
$ gate check
 parts/clock/clock | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 範囲の外を触ったとき、gate は、check を通さず、触ったファイルを知らせる

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ echo new > doc/new.txt
$ git rm -q doc/readme.txt
$ gate check > /dev/null
NG 範囲外: doc/new.txt, doc/readme.txt
gate: check が通らない
(exit 1)
```

## 差分が空のとき、gate は、check を通さない

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ gate check
NG 差分が空
gate: check が通らない
(exit 1)
```

## 変わったファイルが .gate の行の glob に当たるとき、gate は、check で、行の検査を走らせる

検査の表に、`app/**` に当たれば `echo app`、`bad/**` に当たれば `false` を走らせる行がある場合

```状態
コミット済み  app/a.txt
検査の表  app/** echo app
検査の表  bad/** false
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\n  - bad/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n' > ../plan.yml
$ gate start ../plan.yml
開いた: fix: 入力を検証する（範囲: app/**, bad/**）
計画: ../plan.yml
$ echo changed > app/a.txt
$ gate check
app
検査: echo app (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ mkdir bad
$ echo new > bad/x.txt
$ gate check > /dev/null
NG run 失敗: false
gate: check が通らない
(exit 1)
```

## 検査のコマンドには、gate は、対象のファイルを GATE_FILES に1行に1つで渡す

glob が `**` だけの行は、どのファイルが変わっても走る。持ち込みのファイルは、渡さない。検査の表に、`**` で `echo "$GATE_FILES"` を走らせる行がある場合

```状態
コミット済み  app/a.txt
コミット済み  doc/readme.txt
検査の表  ** echo "$GATE_FILES"
```

```console
$ echo memo > doc/readme.txt
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
持ち込み（対象外）: doc/readme.txt
$ echo changed > app/a.txt
$ gate check
app/a.txt
検査: echo "$GATE_FILES" (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 変わったファイルが .gate の行の glob に当たらないとき、gate は、check で、行の検査を走らせない

検査の表に、`doc/**` に当たれば `echo doc` を走らせる行がある場合

```状態
コミット済み  app/a.txt
検査の表  doc/** echo doc
```

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 同じ検査が重なるとき、gate は、check で、1回だけ走らせる

検査の表に、同じ `echo same` を走らせる行が2つある場合

```状態
コミット済み  app/a.txt
検査の表  app/** echo same
検査の表  app/a.txt echo same
```

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check
same
検査: echo same (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## .gate の # で始まる行と空行を、gate は、検査として読まない

検査の表に、コメントと空行がある場合

```状態
コミット済み  app/a.txt
検査の表  # 見出し
検査の表
検査の表  app/** echo app
```

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check
app
検査: echo app (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 範囲のファイルに秘密情報があるとき、gate は、check を通さず、値は出さずに場所を知らせる

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ secret-sample > app/a.txt
$ secret-sample > app/new.txt
$ gate check > /dev/null
NG 秘密情報: app/a.txt:1（github-pat）
NG 秘密情報: app/new.txt:1（github-pat）
gate: check が通らない
(exit 1)
```

## 秘密情報を調べられないとき、gate は、check を通さず、調べられなかったと知らせる

秘密情報を調べる gitleaks が失敗する場合

```状態
コミット済み  app/a.txt
コミット済み  app/b.txt
コミット済み  app/c.txt
コミット済み  doc/readme.txt
コミット済み  parts/clock/clock
コミット済み  parts/clock/spec.md
コミット済み  parts/old/spec.md
コミット済み  parts/legacy/legacy_spec.rb
故障  gitleaks
```

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check > /dev/null
NG 秘密情報を調べられなかった: gitleaks が失敗したので、秘匿情報は調べなかった（broken）
gate: check が通らない
(exit 1)
```

## 持ち込みのファイルを触ったとき、gate は、check も ok も止める

```console
$ echo memo > doc/readme.txt
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
持ち込み（対象外）: doc/readme.txt
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ echo more >> doc/readme.txt
$ gate ok
gate: 持ち込みのファイルを触っている: doc/readme.txt
(exit 1)
$ gate check > /dev/null
NG 持ち込みのファイルを触っている: doc/readme.txt
gate: check が通らない
(exit 1)
```

## start の後にコミットが増えたとき、gate は、check を通さず、ok でもコミットしない

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ echo other > doc/readme.txt
$ git commit -q -m 割り込み doc/readme.txt
$ gate ok
gate: HEAD が進んでいる
(exit 1)
$ gate check > /dev/null
NG HEAD が進んでいる（start 時 <hash>、今 <hash>）
gate: check が通らない
(exit 1)
```

## check で見せた差分のままのとき、gate は、ok で範囲のファイルを start のメッセージでコミットする

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git status --short
$ gate check
gate: gate が開いていない（gate start）
(exit 1)
```

## check のあとに差分が変わったとき、gate は、ok でコミットしない

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ echo changed again > app/a.txt
$ gate ok
gate: 見せた差分と今の差分が違う（gate check をやり直す）
(exit 1)
$ git log --format=%s
first
```

## check をしていないとき、gate は、ok でコミットしない

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate ok
gate: check が通っていない（gate check をやり直す）
(exit 1)
```

## 範囲の中のファイルを削除や移動したとき、gate は、見せた差分のままコミットする

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ rm app/a.txt
$ git rm -q app/b.txt
$ git mv app/c.txt app/d.txt
$ gate check
 app/a.txt            | 1 -
 app/b.txt            | 1 -
 app/{c.txt => d.txt} | 0
 3 files changed, 2 deletions(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-status --format=
D	app/a.txt
D	app/b.txt
R100	app/c.txt	app/d.txt
$ git status --short
```

## 範囲の中のフォルダを移して元の場所にリンクを置いたとき、gate は、見せた差分のままコミットする

```console
$ gate start ../shared.yml
開いた: fix: 入力を検証する（範囲: doc, doc/**, shared/**）
計画: ../shared.yml
$ mkdir shared
$ git mv doc shared/doc
$ ln -s shared/doc doc
$ gate check
 {doc => shared/doc}/readme.txt | 0
 1 file changed, 0 insertions(+), 0 deletions(-)
未追跡: doc
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-status --format=
A	doc
R100	doc/readme.txt	shared/doc/readme.txt
$ git status --short
```

git mv でなく mv で移した場合

```console
$ gate start ../shared.yml
開いた: fix: 入力を検証する（範囲: doc, doc/**, shared/**）
計画: ../shared.yml
$ mkdir shared
$ mv doc shared/doc
$ ln -s shared/doc doc
$ gate check
 doc/readme.txt | 1 -
 1 file changed, 1 deletion(-)
未追跡: doc, shared/doc/readme.txt
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-status --format=
A	doc
R100	doc/readme.txt	shared/doc/readme.txt
$ git status --short
```

## 範囲の中のリンクをフォルダに置き換えたとき、gate は、見せた差分のままコミットする

```console
$ ln -s doc app/link
$ git add app/link
$ git commit -q -m link
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ rm app/link
$ mkdir app/link
$ echo new > app/link/new.txt
$ gate check
 app/link | 1 -
 1 file changed, 1 deletion(-)
未追跡: app/link/new.txt
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-status --format=
D	app/link
A	app/link/new.txt
$ git status --short
```

## check のあとにリンクの指す先が変わったとき、gate は、ok でコミットしない

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ ln -s ../doc app/link
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
未追跡: app/link
通った。ユーザーに差分を見せて ok をもらう
$ ln -sfn ../parts app/link
$ gate ok
gate: 見せた差分と今の差分が違う（gate check をやり直す）
(exit 1)
```

## abort すると、gate は、記録を捨て、作業フォルダの変更を残す

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ echo changed > app/a.txt
$ gate abort
閉じた
$ git status --short
 M app/a.txt
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
```

## まとまりを開いている間、gate は、もう1つの start を断る

```console
$ gate start ../app.yml
開いた: fix: 入力を検証する（範囲: app/**）
計画: ../app.yml
$ gate start ../doc.yml
gate: すでに「fix: 入力を検証する」が開いている。gate ok か gate abort で閉じる
(exit 1)
```

## まとまりを開いていないとき、gate は、check・ok を断る

```console
$ gate check
gate: gate が開いていない（gate start）
(exit 1)
$ gate ok
gate: gate が開いていない（gate start）
(exit 1)
```

