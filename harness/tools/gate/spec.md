# gate

gate は、小さな直し1つぶんを、ユーザーに見せた差分と同じ物だけコミットする道具。
使う順は、`gate start` で直しを開き、ファイルを直し、`gate check` で検査して差分を見せ、`gate ok` でコミットする。開いた直しを「まとまり」と呼ぶ。やめるときは `gate abort` を打つ。

言葉の意味:

- 範囲: 計画の scope に書く、触ってよいファイルの glob の一覧（`app/**` など）。計画の scope を書き換えれば、開いたまま足せる
- 持ち込み: start の時点ですでにあった、範囲の外の、コミットしていない変更。まとまりの対象にしない
- 計画: start に渡す YAML のファイル。`title`・`purpose`（文）と、`scope`・`spec`・`design`（空でない文の配列）の5つのキーを持つ。読み方は tools/lib/plan.rb
- `.gate`: リポジトリの一番上に置く、触った場所に合う検査の表。1行に「glob コマンド」を書き、状態では `検査の表  glob コマンド` と書く。どのリポジトリにも当てる表は tools/gate/checks にあり、秘密情報とコメントの検査はそこにある
- 仕様: 部品のフォルダに置く `spec.md`。`## ` で始まる行が規則。gate が知っている仕様の形はこれだけで、`spec.md` が無い部品は仕様が無い物として扱う

例の読み方: `$` の行が打ったコマンド、続く行が画面に出た物。`(exit 1)` はコマンドが失敗で終わったこと。
check の画面は標準エラーに出る。`> /dev/null 2>&1 || true` は、画面を見せずに check を打つ（失敗しても先へ進む）時に付ける。
`<hash>` は、毎回変わるコミットの番号の短い形。行末の `<s>` は、毎回変わる、その行の検査にかかった時間。`secret-sample` は、秘密情報に見える偽の1行を出す。
`fake-review` は、環境変数 GATE_REVIEW で渡す偽の review で、何も言わなければ全部合格を返す。check の画面は、plan・files・checks・spec・review の5段を、この順に出す。印は `✓`（通った）・`✗`（直さないと通らない）・`·`（直さなくても通る）の3つ。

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
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
```

## start の時点で範囲の外にコミットしていない変更があると、gate は、持ち込みとして対象から外す

```console
$ echo memo > doc/readme.txt
$ echo memo > memo.txt
$ git add doc/readme.txt
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
carried in (left alone): doc/readme.txt, memo.txt
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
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
gate: plan has missing or malformed keys: purpose, scope, spec, design
(exit 1)
$ printf 'title: [' > ../plan.yml
$ gate start ../plan.yml
gate: plan has missing or malformed keys: yaml
(exit 1)
$ gate start ../none.yml
gate: no plan file: ../none.yml
(exit 1)
```

## 計画のファイルのほかを渡すと、gate は、使い方を出して、開かない

```console
$ gate start
gate: usage: gate start <plan.yml>
(exit 1)
$ gate start ../app.yml --msg x
gate: usage: gate start <plan.yml>
(exit 1)
$ gate start step 'app/**'
gate: usage: gate start <plan.yml>
(exit 1)
```

## 計画の scope か design を書き換えると、gate は、check の plan の段で知らせ、新しい scope を範囲にする

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > doc/readme.txt
$ gate check
plan     fix: 入力を検証する
files    ✗ outside scope: doc/readme.txt
           add it to scope in the plan if it belongs to this work

✗ FAILED · not counted <s>
(exit 1)
$ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\n  - doc/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n' > ../app.yml
$ gate check
plan     fix: 入力を検証する
         · scope changed
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate check
plan     fix: 入力を検証する
         · scope changed
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
```

## 計画の title・purpose・spec を書き換えると、gate は、check を通さず、開き直すように返す

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 別の仕様\ndesign:\n  - 設計\n' > ../app.yml
$ gate check
plan     fix: 入力を検証する
         · plan file changed
         ✗ title, purpose or spec changed since start (gate abort, then gate start)

✗ FAILED · not counted <s>
(exit 1)
```

## 計画を渡して start すると、gate は、計画を review-plan に読ませ、必須の指摘を見つけたら開かない

```状態
コミット済み  app/a.txt
計画のレビュー  {"findings":[{"place":"仕様 1","text":"何を見れば満たしたか分からない","required":true,"reason":"できたかを決められない","evidence":"計画 仕様 1"}]}
```

```console
$ gate start ../app.yml
required finding F1 (仕様 1): 何を見れば満たしたか分からない
gate: plan review found a required issue; not opened
(exit 1)
$ test -e .git/gate.json || echo 開いていない
開いていない
```

## 計画のレビューを実行できないと、gate は、理由を出して開かない

```状態
コミット済み  app/a.txt
計画のレビュー失敗
```

```console
$ gate start ../app.yml
gate: plan review could not run: AI call failed (<場所>/bin/fake-plan-ai): broken
(exit 1)
```

## 不合格が3回になると、gate は、check を断り、開き直しても同じ計画の間は断り続け、title・purpose・spec を変えると数え直す

```状態
コミット済み  app/a.txt
レビュー失敗
```

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null 2>&1 || true
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
review   ✗ review failed: broken

✗ FAILED · attempt 3 of 3 <s>
(exit 1)
$ gate check
gate: 3 failures. change title, purpose or spec in the plan, then gate abort and gate start again
(exit 1)
$ gate abort
closed
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ gate check
gate: 3 failures. change title, purpose or spec in the plan, then gate abort and gate start again
(exit 1)
$ gate abort
closed
$ printf 'title: "fix: 入力を検証する"\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 別の仕様\ndesign:\n  - 設計\n' > ../app.yml
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null 2>&1 || true
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
review   ✗ review failed: broken

✗ FAILED · attempt 3 of 3 <s>
(exit 1)
```

## 範囲の中にコミットしていない変更が start の前からあると、gate は、まとまりの対象に入れる

```console
$ echo early > app/a.txt
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
```

## 計画のファイルが start の後に変わったとき、gate は、check の plan の段で知らせ、前の check を無効にする

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丁\n' > ../plan.yml
$ gate ok
gate: diff changed since check (run gate check again)
(exit 1)
$ gate check
plan     fix: 入力を検証する
         · design changed
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
```

## check のあとに .gate が変わったとき、gate は、ok でコミットしない

```console
$ echo changed > app/a.txt
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ echo '# 足した' >> .gate
$ gate ok
gate: diff changed since check (run gate check again)
(exit 1)
```

## 検査が全部通ったとき、gate は、review のコマンドを計画と基準と起点を付けて呼ぶ

review のコマンドは環境変数 GATE_REVIEW（例では fake-review）。対象のファイルは環境変数 GATE_FILES、成功した検査のコマンドは GATE_CHECKS で渡す。判定が全部合格なら、check は通る場合

```状態
コミット済み  app/a.txt
検査の表  app/** echo app
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✓ echo app <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ cat ../review.checks
tools/gate/secrets
tools/review/check-comments
echo app
$ cat ../review.args
--plan <場所>/plan.yml --criteria <場所>/criteria.yml --base <hash>
$ cat ../review.files
app/a.txt
$ gate ok
committed: <hash> fix: 入力を検証する
```

## レビューの答えに欠けか不合格があると、gate は、check を通さず、理由を出して不合格に数える

確認項目の欠け、不合格の項目、実在しない根拠、判定の無い指摘、必須の指摘のどれでも、check は通らない場合

```状態
コミット済み  app/a.txt
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ echo changed > app/a.txt
$ printf '%s' '{"findings":[],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[]}' > ../review.json
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✗ 変更しやすい / 責務が分かれている (missing from the review)
review   ✓ no findings

✗ FAILED · attempt 1 of 3 <s>
(exit 1)
$ printf '%s' '{"findings":[],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":false,"evidence":{"file":"app/a.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[]}' > ../review.json
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✗ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✗ FAILED · attempt 2 of 3 <s>
(exit 1)
$ gate abort
closed
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙1\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ printf '%s' '{"findings":[],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/none.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[]}' > ../review.json
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✗ 価値がある / 目的を満たしている (evidence not found)
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✗ FAILED · attempt 1 of 3 <s>
(exit 1)
$ printf '%s' '{"findings":[{"id":"F1","by":"first","file":"app/a.txt","line":1,"text":"読めない"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[]}' > ../review.json
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✗ app/a.txt:1  読めない (no decision)

✗ FAILED · attempt 2 of 3 <s>
(exit 1)
$ gate abort
closed
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙2\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ printf '%s' '{"findings":[{"id":"F1","by":"first","file":"app/a.txt","line":1,"text":"読めない"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[{"finding":"F1","required":true,"reason":"目的に反する"}]}' > ../review.json
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✗ app/a.txt:1  読めない (目的に反する)

✗ FAILED · attempt 1 of 3 <s>
(exit 1)
$ printf '%s' '{"findings":[{"id":"F1","by":"first","file":"app/a.txt","line":1,"text":"読めない"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.txt","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.txt","line":1}}],"decisions":[{"finding":"F1","required":false,"reason":"どの項目にも当たらない"}]}' > ../review.json
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   · app/a.txt:1  読めない

✓ PASSED · gate ok to commit <s>
```

## レビューのコマンドが失敗すると、gate は、check を通さず、不合格に数える

```状態
コミット済み  app/a.txt
レビュー失敗
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
review   ✗ review failed: broken

✗ FAILED · attempt 1 of 3 <s>
(exit 1)
```

## 自動チェックが失敗したとき、gate は、レビューを呼ばず、不合格に数えない

```状態
コミット済み  app/a.txt
検査の表  app/** false
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ echo changed > app/a.txt
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null 2>&1 || true
$ gate check > /dev/null 2>&1 || true
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✗ false <s>

✗ FAILED · not counted <s>
(exit 1)
$ test -e ../review.args || echo 呼んでいない
呼んでいない
```

## 範囲の中だけを触ったとき、gate は、check を通して5段の画面を出す

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ echo new > app/new.txt
$ gate check
plan     fix: 入力を検証する
files    2 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
```

## 下のフォルダで check を打っても、gate は、先頭で打った時と同じに、.gate の検査を走らせて止める

```状態
コミット済み  app/a.txt
検査の表  app/** false
```

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ cd app && gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✗ false <s>

✗ FAILED · not counted <s>
(exit 1)
```

## 下のフォルダで check が通ったあと、gate は、先頭で ok を打っても、先頭で check が通ったあと下で ok を打っても、コミットする

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ cd app && gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
$ printf 'title: "fix: 続き"\npurpose: 目的\nscope:\n  - app/**\nspec:\n  - 仕様\ndesign:\n  - 設計\n' > ../next.yml
$ gate start ../next.yml
opened: fix: 続き (scope: app/**)
plan: ../next.yml
$ echo again > app/a.txt
$ gate check
plan     fix: 続き
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ cd app && gate ok
committed: <hash> fix: 続き
```

## 下のフォルダで GATE_CRITERIA に相対パスを渡しても、gate は、打った場所から見た同じファイルを、自分と review の両方で読む

```状態
コミット済み  app/a.txt
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ echo changed > app/a.txt
$ cd app && GATE_CRITERIA=../../criteria.yml gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ cat ../review.args
--plan <場所>/plan.yml --criteria <場所>/criteria.yml --base <hash>
```

## ok でコミットすると、gate は、記録を足し、gate log は、コミットの名前・題・check の回を新しい順に出す

記録が無いうちの gate log は、無いと言って成功で終わる場合

```console
$ gate log
no records
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
$ gate log
<hash>  fix: 入力を検証する  ✓ PASSED · attempt 1
$ test -f .git/gate/log.jsonl && echo ある
ある
```

## gate log にコミットを渡すと、gate は、check の画面を1回目から順に出し、知らないコミットなら失敗で終わる

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ echo again > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
$ gate log $(git rev-parse --short HEAD)
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate log 0000000
gate: no record: 0000000
(exit 1)
```

## 検査のコマンドが失敗すると、gate は、出力を画面と記録に入れ、gate log が、失敗した check の分も出し直す

```状態
コミット済み  app/a.txt
検査の表  app/** test -f app/fixed || { echo 失敗の中身; exit 1; }
```

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check > /dev/null 2>&1 || true
$ touch app/fixed
$ gate check
plan     fix: 入力を検証する
files    2 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✓ test -f app/fixed || { echo 失敗の中身; exit 1; } <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
$ gate log $(git rev-parse --short HEAD)
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✗ test -f app/fixed || { echo 失敗の中身; exit 1; } <s>
             失敗の中身

✗ FAILED · not counted <s>
plan     fix: 入力を検証する
files    2 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✓ test -f app/fixed || { echo 失敗の中身; exit 1; } <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
```

## レビューまで進んだ作業を abort すると、gate は、記録に残し、レビューまで進んでいない作業を abort しても、記録に残さない

```状態
コミット済み  app/a.txt
```

```console
$ printf 'title: "fix: 入力を検証する"\npurpose: 甲\nscope:\n  - app/**\nspec:\n  - 乙\ndesign:\n  - 丙\n' > ../plan.yml
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate abort
closed
$ gate start ../plan.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../plan.yml
$ gate abort
closed
$ gate log
-------  fix: 入力を検証する  ✗ ABORTED · attempt 1
```

## worktree の下のフォルダで打っても、gate は、worktree の先頭で打った時と同じに動く

```console
$ git worktree add -q ../side -b side
$ cd ../side/app && gate start ../../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../../app.yml
$ echo changed > ../side/app/a.txt
$ cd ../side/app && gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ cd ../side/app && gate ok
committed: <hash> fix: 入力を検証する
```

## 仕様を直したとき、gate は、check で、消えた行と足された行を、差分の最初に出す

```console
$ gate start ../parts.yml
opened: fix: 入力を検証する (scope: parts/**)
plan: ../parts.yml
$ echo '## 規則3' >> parts/clock/spec.md
$ printf '# 部品\n\n## 規則1\n\n```console\n$ run 1\n```\n' > parts/old/spec.md
$ gate check
plan     fix: 入力を検証する
files    2 in scope
         spec changed: parts/clock/spec.md
         +## 規則3
         spec changed: parts/old/spec.md
         -## 規則2
         -```console
         -$ run 2
         -```
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
```

## 仕様が変わっていないとき、gate は、check で、仕様の変更を出さない

```console
$ gate start ../parts.yml
opened: fix: 入力を検証する (scope: parts/**)
plan: ../parts.yml
$ echo changed > parts/clock/clock
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
```

## 範囲の外を触ったとき、gate は、check を通さず、触ったファイルを知らせる

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ echo new > doc/new.txt
$ git rm -q doc/readme.txt
$ gate check
plan     fix: 入力を検証する
files    ✗ outside scope: doc/new.txt, doc/readme.txt
           add it to scope in the plan if it belongs to this work

✗ FAILED · not counted <s>
(exit 1)
```

## 差分が空のとき、gate は、check を通さない

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ gate check
plan     fix: 入力を検証する
files    ✗ no changes

✗ FAILED · not counted <s>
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
opened: fix: 入力を検証する (scope: app/**, bad/**)
plan: ../plan.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✓ echo app <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ mkdir bad
$ echo new > bad/x.txt
$ gate check
plan     fix: 入力を検証する
files    2 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✓ echo app <s>
         ✗ false <s>

✗ FAILED · not counted <s>
(exit 1)
```

## 検査のコマンドには、gate は、対象のファイルを GATE_FILES に1行に1つで渡す

glob が `**` だけの行は、どのファイルが変わっても走る。持ち込みのファイルは、渡さない。検査の表に、`**` で、GATE_FILES が `app/a.txt` だけの時にだけ通る検査を走らせる行がある場合

```状態
コミット済み  app/a.txt
コミット済み  doc/readme.txt
検査の表  ** test "$GATE_FILES" = app/a.txt
```

```console
$ echo memo > doc/readme.txt
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
carried in (left alone): doc/readme.txt
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✓ test "$GATE_FILES" = app/a.txt <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
```

## 変わったファイルが .gate の行の glob に当たらないとき、gate は、check で、行の検査を走らせない

検査の表に、`doc/**` に当たれば `echo doc` を走らせる行がある場合

```状態
コミット済み  app/a.txt
検査の表  doc/** echo doc
```

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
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
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✓ echo same <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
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
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
         ✓ echo app <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
```

## 範囲のファイルに秘密情報があるとき、gate は、check を通さず、値は出さずに場所を知らせる

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ secret-sample > app/a.txt
$ secret-sample > app/new.txt
$ gate check
plan     fix: 入力を検証する
files    2 in scope
checks   ✗ tools/gate/secrets <s>
             app/a.txt:1（github-pat）
             app/new.txt:1（github-pat）
         ✓ tools/review/check-comments <s>

✗ FAILED · not counted <s>
(exit 1)
```

## 範囲のファイルにコメントを足したとき、gate は、check を通さず、足したコメントの場所を知らせる

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ printf '# 足した\nx = 1\n' > app/new.rb
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✗ tools/review/check-comments <s>
             app/new.rb:1（# 足した）

✗ FAILED · not counted <s>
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
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✗ tools/gate/secrets <s>
             gitleaks が失敗したので、秘匿情報は調べなかった（broken）
         ✓ tools/review/check-comments <s>

✗ FAILED · not counted <s>
(exit 1)
```

## 持ち込みのファイルを触ったとき、gate は、check も ok も止める

```console
$ echo memo > doc/readme.txt
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
carried in (left alone): doc/readme.txt
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ echo more >> doc/readme.txt
$ gate ok
gate: touched carried-in files: doc/readme.txt
(exit 1)
$ gate check
plan     fix: 入力を検証する
files    ✗ touched carried-in files: doc/readme.txt

✗ FAILED · not counted <s>
(exit 1)
```

## start の後にコミットが増えたとき、gate は、check を通さず、ok でもコミットしない

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ echo other > doc/readme.txt
$ git commit -q -m 割り込み doc/readme.txt
$ gate ok
gate: HEAD moved since start
(exit 1)
$ gate check
plan     fix: 入力を検証する
files    ✗ HEAD moved (start <hash>, now <hash>)

✗ FAILED · not counted <s>
(exit 1)
```

## check で見せた差分のままのとき、gate は、ok で範囲のファイルを start のメッセージでコミットする

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
$ git status --short
$ gate check
gate: gate is not open (gate start)
(exit 1)
```

## check のあとに差分が変わったとき、gate は、ok でコミットしない

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ echo changed again > app/a.txt
$ gate ok
gate: diff changed since check (run gate check again)
(exit 1)
$ git log --format=%s
first
```

## check をしていないとき、gate は、ok でコミットしない

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate ok
gate: check has not passed (run gate check)
(exit 1)
```

## 範囲の中のファイルを削除や移動したとき、gate は、見せた差分のままコミットする

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ rm app/a.txt
$ git rm -q app/b.txt
$ git mv app/c.txt app/d.txt
$ gate check
plan     fix: 入力を検証する
files    4 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
$ git show --name-status --format=
D	app/a.txt
D	app/b.txt
R100	app/c.txt	app/d.txt
$ git status --short
```

## 範囲の中のフォルダを移して元の場所にリンクを置いたとき、gate は、見せた差分のままコミットする

```console
$ gate start ../shared.yml
opened: fix: 入力を検証する (scope: doc, doc/**, shared/**)
plan: ../shared.yml
$ mkdir shared
$ git mv doc shared/doc
$ ln -s shared/doc doc
$ gate check
plan     fix: 入力を検証する
files    3 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
$ git show --name-status --format=
A	doc
R100	doc/readme.txt	shared/doc/readme.txt
$ git status --short
```

git mv でなく mv で移した場合

```console
$ gate start ../shared.yml
opened: fix: 入力を検証する (scope: doc, doc/**, shared/**)
plan: ../shared.yml
$ mkdir shared
$ mv doc shared/doc
$ ln -s shared/doc doc
$ gate check
plan     fix: 入力を検証する
files    3 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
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
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ rm app/link
$ mkdir app/link
$ echo new > app/link/new.txt
$ gate check
plan     fix: 入力を検証する
files    2 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ gate ok
committed: <hash> fix: 入力を検証する
$ git show --name-status --format=
D	app/link
A	app/link/new.txt
$ git status --short
```

## check のあとにリンクの指す先が変わったとき、gate は、ok でコミットしない

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ ln -s ../doc app/link
$ gate check
plan     fix: 入力を検証する
files    2 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ ln -sfn ../parts app/link
$ gate ok
gate: diff changed since check (run gate check again)
(exit 1)
```

## abort すると、gate は、記録を捨て、作業フォルダの変更を残す

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate abort
closed
$ git status --short
 M app/a.txt
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
```

## まとまりを開いている間、gate は、もう1つの start を断る

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ gate start ../doc.yml
gate: already open: fix: 入力を検証する (gate ok or gate abort first)
(exit 1)
```

## まとまりを開いていないとき、gate は、check・ok を断る

```console
$ gate check
gate: gate is not open (gate start)
(exit 1)
$ gate ok
gate: gate is not open (gate start)
(exit 1)
```

## .gate に古い @review の行が残っているとき、gate は、checks の段で止め、消すように知らせる

```状態
コミット済み  app/a.txt
検査の表  @review fake-review
```

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✗ .gate has an old @review line (review is always called now; remove the line)

✗ FAILED · not counted <s>
(exit 1)
```

## review のコマンドを替えて ok を打つと、gate は、check で見せた差分と違うとして、コミットしない

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    1 in scope
checks   ✓ tools/gate/secrets <s>
         ✓ tools/review/check-comments <s>
spec     ✓ 価値がある / 目的を満たしている
         ✓ 変更しやすい / 責務が分かれている
review   ✓ no findings

✓ PASSED · gate ok to commit <s>
$ GATE_REVIEW=true gate ok
gate: diff changed since check (run gate check again)
(exit 1)
```

## git のリポジトリの外で spec_changes を打つと、gate は、理由を出して失敗で終わる

```console
$ cd / && GATE_FILES=parts/clock/spec.md spec_changes 2> /dev/null; echo $?
1
```

## GATE_FILES が空のまま secrets を打つと、gate は、何も見つけず成功で終わる

```console
$ secrets
$ echo $?
0
```

## spec_changes が失敗したとき、gate は、files の段を通さず、失敗を知らせる

仕様の変更を出す spec_changes が失敗する場合

```状態
コミット済み  app/a.txt
故障  spec_changes
```

```console
$ gate start ../app.yml
opened: fix: 入力を検証する (scope: app/**)
plan: ../app.yml
$ echo changed > app/a.txt
$ gate check
plan     fix: 入力を検証する
files    ✗ spec_changes failed: broken

✗ FAILED · not counted <s>
(exit 1)
```
