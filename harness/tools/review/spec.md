# review

review は、成果物が基準に合うかを調べる道具。道具は2つ。足されたコメントを調べる `check-comments` と、2つのレビューと受け入れ判定を行う `review` 本体。
`check-comments` は、作業フォルダで、HEAD と違うファイル（新しいファイルも。環境変数 GATE_FILES があれば、そこに並べたファイルだけ）に足されたコメントを、`ファイル:行（コメントの文）` の形で標準エラー出力に出し、終了コード1で終わる。無ければ何も出さず、終了コード0。
「理由: 」「例: 」で始まるコメント、shebang、道具への指示（eslint、rubocop: など）は、足されたコメントに数えない。

`review --plan <計画のファイル> --criteria <acceptance-criteria.md> [--base <コミット>]` は、作業フォルダの差分（既定は HEAD から）を、初見レビューと敵対的レビューに同時に読ませ、その指摘に id を振ってから、受け入れ判定に渡す。標準出力に、指摘・確認項目ごとの合否・指摘ごとの必須か任意かを持つ JSON を1つ出す。
AI を呼ぶコマンドは環境変数 `REVIEW_AI`（標準入力で指示文を受け、答えを出す）。例では、決まった答えを返す偽物に差し替える。1回の呼び出しは `REVIEW_AI_TIMEOUT_SECONDS` 秒（既定300）で打ち切る。
AI の失敗・時間切れ・JSON でない出力のとき、`review` は、理由を標準エラー出力に出して、終了コード1で終わる。

どの例も、作業フォルダは git のリポジトリで、`app/a.rb`（`x = 1`）が `first` というメッセージでコミットしてある。1つ上のフォルダに、計画 `plan.md` と、確認項目が2つの `criteria.md` がある。

```状態
コミット済み  app/a.rb  x = 1\n
```

## コメントが足されたファイルがあると、review は、ファイルと行を出して失敗で終わる

新しいファイルを `git add -N` した場合

```console
$ printf 'x = 1\n# 説明\n' > app/new.rb
$ git add -N app/new.rb
$ check-comments
app/new.rb:2（# 説明）
(exit 1)
```

## コメントが既存のファイルに足されたとき、review は、足された行だけを出す

```状態
コミット済み  app/b.rb  # 前から\nx = 1\n
```

```console
$ printf '# 前から\nx = 1\n  # 足した\n' > app/b.rb
$ check-comments
app/b.rb:3（# 足した）
(exit 1)
```

## 「理由: 」か「例: 」のコメント、shebang、道具への指示だけが足されたとき、review は、何も出さない

「理由: 」と「例: 」は guardrails/comment の hook が1回確かめる場合

```状態
コミット済み  app/tool.sh  x=1\n
```

```console
$ printf '#!/bin/sh\n# 理由: Safari は 100vh にツールバーを含める\n# 例: ~/work/toypo-api\n# shellcheck disable=SC2086\nx=1\n' > app/tool.sh
$ check-comments
$ echo $?
0
```

## コメントのあるファイルを移すか名前を変えたとき、review は、何も出さない

```状態
コミット済み  app/old.rb  # 前から\nx = 1\n
```

```console
$ mv app/old.rb app/renamed.rb
$ check-comments
$ echo $?
0
```

## 字下げだけを変えたとき、review は、何も出さない

```状態
コミット済み  app/c.rb  # 前から\nx = 1\n
```

```console
$ printf 'if y\n  # 前から\n  x = 1\nend\n' > app/c.rb
$ check-comments
$ echo $?
0
```

## GATE_FILES があるとき、review は、GATE_FILES に並べたファイルだけを調べる

`GATE_FILES` は、環境変数。調べるファイルを1行に1つで並べる場合

```状態
コミット済み  app/b.rb  x = 1\n
```

```console
$ printf '# 持ち込み\n' > app/carried.rb
$ printf 'x = 1\n# 足した\n' > app/b.rb
$ GATE_FILES=app/b.rb check-comments
app/b.rb:2（# 足した）
(exit 1)
$ GATE_FILES=app/carried.rb check-comments
app/carried.rb:1（# 持ち込み）
(exit 1)
$ GATE_FILES= check-comments
$ echo $?
0
```

## 判定がそろうと、review は、指摘に id を振り、判定の答えと並べた JSON を出す

```状態
コミット済み  app/a.rb  x = 1\n
敵対的  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.md --criteria ../criteria.md
{"findings":[{"id":"F1","by":"adversarial","file":"app/a.rb","line":1,"text":"空が通る"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.rb","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.rb","line":1}}],"decisions":[]}
```

## 判定が指摘を必須としても、review は、答えを変えずに出して成功で終わる

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"意図が読めない"}]}
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":false,"evidence":{"file":"app/a.rb","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.rb","line":1}}],"decisions":[{"finding":"F1","required":true,"reason":"目的に反する"}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.md --criteria ../criteria.md
{"findings":[{"id":"F1","by":"first","file":"app/a.rb","line":1,"text":"意図が読めない"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":false,"evidence":{"file":"app/a.rb","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.rb","line":1}}],"decisions":[{"finding":"F1","required":true,"reason":"目的に反する"}]}
```

## 判定の出力に確認項目が欠けていても、review は、補わずに出す

```状態
コミット済み  app/a.rb  x = 1\n
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.rb","line":1}}],"decisions":[]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.md --criteria ../criteria.md
{"findings":[],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.rb","line":1}}],"decisions":[]}
```

## GATE_FILES があるとき、review は、GATE_FILES のファイルの差分だけを AI に渡す

```状態
コミット済み  app/a.rb  x = 1\n
コミット済み  app/b.rb  y = 1\n
```

```console
$ echo 'x = 2' > app/a.rb
$ echo 'y = 2' > app/b.rb
$ GATE_FILES=app/b.rb review --plan ../plan.md --criteria ../criteria.md > /dev/null
$ grep -c '^diff --git' ../ai/first.prompt
1
$ grep -c 'app/a.rb' ../ai/judge.prompt || true
0
```

## GATE_CHECKS があるとき、review は、成功した検査として判定に伝える

`GATE_CHECKS` は、環境変数。成功した検査のコマンドを1行に1つで並べる場合

```console
$ echo 'x = 2' > app/a.rb
$ GATE_CHECKS=harness/doctor review --plan ../plan.md --criteria ../criteria.md > /dev/null
$ grep -c '^- harness/doctor' ../ai/judge.prompt
1
$ grep -c '成功した検査' ../ai/first.prompt || true
0
```

## AI の呼び出しが失敗すると、review は、理由を標準エラー出力に出して失敗で終わる

```状態
コミット済み  app/a.rb  x = 1\n
失敗  判定
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.md --criteria ../criteria.md
review: AI の呼び出しが失敗（<場所>/bin/fake-ai）: boom
(exit 1)
```

## AI の呼び出しが時間内に終わらないと、review は、時間切れを標準エラー出力に出して失敗で終わる

```状態
コミット済み  app/a.rb  x = 1\n
遅い  初見
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.md --criteria ../criteria.md
review: AI の呼び出しが 1秒で終わらなかった（<場所>/bin/fake-ai）
(exit 1)
```

## AI の出力が JSON でないと、review は、出力の頭を標準エラー出力に出して失敗で終わる

```状態
コミット済み  app/a.rb  x = 1\n
判定  合格です
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.md --criteria ../criteria.md
review: AI の出力が JSON でない: 合格です
(exit 1)
```

## 計画か基準のファイルが無いと、review は、AI を呼ばずに、無いファイルを標準エラー出力に出して失敗で終わる

```console
$ review --plan ../none.md --criteria ../criteria.md
review: ファイルが無い: ../none.md
(exit 1)
```

## 見本を空のフォルダに広げると、review は、変更前をコミット済みにし、変更を作業フォルダに置いた git のリポジトリを作る

見本は `samples/<名前>/` にあり、変更前のファイル一式（`before/`）、変更（`change.diff`）、計画（`plan.md`）、正解の一覧（`answers.tsv`）を持つ。広げた先に、正解の一覧は入らない場合

```console
$ expand loans-fee ../out
$ git -C ../out status --short
 M lib/loan.rb
 M test/loan_test.rb
$ git -C ../out log --format=%s
initial
$ ls ../out
CLAUDE.md
docs
lib
plan.md
test
```

## 見本の名前が無いか、広げる先が空のフォルダでないと、review は、理由を標準エラー出力に出して失敗で終わる

```console
$ expand none ../out
expand: 見本が無い: none
(exit 1)
$ expand loans-fee app
expand: 空のフォルダでない: app
(exit 1)
```

## 使い方を聞かれると、review は、何をする道具かを1行目に出す

```console
$ check-comments --help | head -1
check-comments - list the comments added since HEAD in this folder's git changes
$ expand --help | head -1
expand - spread one review sample into an empty folder as a git repository
$ review --help | head -1
review - read the git changes of this folder as a first-time reviewer and an adversarial reviewer, then judge them against the acceptance criteria
```
