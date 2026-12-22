# review

review は、成果物が基準に合うかを調べる道具。道具は3つ。足されたコメントを調べる `check-comments`、2つのレビューと受け入れ判定を行う `review` 本体、作る前の計画を読む `review-plan`。
`check-comments` は、作業フォルダで、HEAD と違うファイル（新しいファイルも。環境変数 GATE_FILES があれば、そこに並べたファイルだけ）に足されたコメントを、`ファイル:行（コメントの文）` の形で標準エラー出力に出し、終了コード1で終わる。無ければ何も出さず、終了コード0。
「理由: 」「例: 」で始まるコメント、shebang、道具への指示（eslint、rubocop: など）は、足されたコメントに数えない。

`review --plan <計画のファイル> --criteria <acceptance-criteria.yml> [--base <コミット>] [--save-result <ファイル>]` は、作業フォルダの差分（既定は HEAD から）を、初見レビューと敵対的レビューに同時に読ませ、その指摘に id を振ってから、まず指摘の確かめに渡し、その結果（指摘ごとの必須か任意か）を添えて受け入れ判定に渡す。確かめは指摘ごとの必須か任意かを、たどった場面（scene）と引用した行（trace）と一緒に決め、判定は確認項目ごとの合否を決める。合否は review が決める。判定が不合格にした項目のうち、必須の指摘が付いていない項目（findings が空か、並べた id に必須の指摘が無い）は不合格に数えず、合格として扱い、その項目ごとに「指摘の無い不合格を捨てた: 基準 / 項目」を1行出す。確認項目の欠け・必須の指摘の付いた不合格・実在しない根拠・判定の無い指摘・必須の指摘のどれかがあれば不合格で、標準出力に、問題を1件1行で出す。問題が無ければ `pass` の1行を出す（捨てた項目があればその行の後）。終了コードは、合格が0、不合格が1、実行できない（AI の失敗・時間切れ・JSON でない出力・無いファイル・基準が読めない）が2。`--save-result` を渡すと、指摘・確認項目ごとの合否・指摘ごとの必須か任意かを持つ JSON を1つ、記録用にそのファイルへ書く。
既定のコマンドの AI には、役ごとに答えの形（JSON Schema）を渡す。答えの JSON の中に `structured_output` があれば、その中身を答えとして読む。答え全体が JSON として読めなければ、前置きの文があっても、囲みがあっても、読まずに失敗にする。review-plan と `samples/measure` の AI にも、同じに答えの形を渡す。
AI を呼ぶコマンドは環境変数 `REVIEW_AI`（標準入力で指示文を受け、答えを出す）。例では、決まった答えを返す偽物に差し替える。差分が大きい（20,000 バイトを超える）ときは、1回の呼び出しが読む量を抑えるため、差分をファイル単位で分け、初見と敵対的の読みを、分けた部分ごとに同時に呼ぶ。指摘の確かめも、指摘4件ごとに分けて同時に呼ぶ。1回の呼び出しは `REVIEW_AI_TIMEOUT_SECONDS` 秒で打ち切る（既定のコマンドと秒数は tools/lib/ask_ai.rb）。例では、時間切れを確かめる例（状態に `遅い` がある例）だけ打ち切りを1秒にし、ほかの例では負荷で偽物の起動が遅れても届かない60秒にする。
AI の失敗・時間切れ・JSON でない出力のとき、`review` は、理由を標準エラー出力に出して、終了コード2で終わる。

CLAUDE_GO=1 の端末で `REVIEW_AI`（measure では `MEASURE_AI`）を渡していないとき、review・review-plan・measure は、同じプロセス内のスレッドで、127.0.0.1 の空きポートに thinking を切る局所プロキシ（tools/review/thinking_off_proxy.rb）を立て、claude -p の子プロセスの `ANTHROPIC_BASE_URL` だけをそこに向ける。上流は元の `ANTHROPIC_BASE_URL` で、上流が https でも通す。プロキシは /v1/messages への POST の本文に `thinking:{type:disabled}` を足す。本文が JSON と読めない呼び出し、messages への POST でない呼び出し、messages 以外のパスは本文を変えずに通す。ヘッダ（認証・x-opencode-session）はそのまま転送し、応答は読み替えず、受けた順に流す。鍵と本文はログにもファイルにも残さない。上流につながらないときは 502 を返す。URL が読めないか http(s) でないときと、`ANTHROPIC_BASE_URL` が空のときは、プロキシを起動しない。review と review-plan と measure は、終わる（成功・失敗・時間切れのどれでも）とプロキシを止める。これらは確かめの節の例で確かめる。


どの例も、作業フォルダは git のリポジトリで、`app/a.rb`（`x = 1`）が `first` というメッセージでコミットしてある。1つ上のフォルダに、計画 `plan.yml` と、確認項目が2つの `criteria.yml` がある。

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
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ cat ../result.json
{"findings":[{"id":"F1","by":"adversarial","file":"app/a.rb","line":1,"text":"空が通る"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.rb","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.rb","line":1}}],"decisions":[]}
```

## 確かめが、実在する行を引いて指摘を必須とすると、review は、答えを変えずに出して成功で終わる

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"意図が読めない"}]}
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":false,"evidence":{"file":"app/a.rb","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.rb","line":1}}]}
確かめ  {"decisions":[{"finding":"F1","scene":"2 が入る","trace":[{"file":"app/a.rb","line":1,"quote":"x = 2"}],"reason":"目的に反する","required":true}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ cat ../result.json
{"findings":[{"id":"F1","by":"first","file":"app/a.rb","line":1,"text":"意図が読めない"}],"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":false,"evidence":{"file":"app/a.rb","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.rb","line":1}}],"decisions":[{"finding":"F1","scene":"2 が入る","trace":[{"file":"app/a.rb","line":1,"quote":"x = 2"}],"reason":"目的に反する","required":true}]}
```

## 必須とした指摘に引用が無いか、引用した行がファイルにも差分にも無いと、review は、任意にして理由に書く

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"},{"file":"app/a.rb","line":1,"text":"名前が曖昧"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"","trace":[],"reason":"壊れる","required":true},{"finding":"F2","scene":"","trace":[{"file":"app/a.rb","line":1,"quote":"y = 3"}],"reason":"読めない","required":true}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -o '"reason":"[^"]*","required":[a-z]*' ../result.json
"reason":"no quote. 壊れる","required":false
"reason":"quoted line not found: app/a.rb:1. 読めない","required":false
```

## 引用した先が UTF-8 でないファイルでも、review は、落ちずに引用した行を探す

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"","trace":[{"file":"app/b.dat","line":1,"quote":"y"}],"reason":"壊れる","required":true}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ printf '\377\376\n' > app/b.dat
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -o '"reason":"[^"]*","required":[a-z]*' ../result.json
"reason":"quoted line not found: app/b.dat:1. 壊れる","required":false
```

## 確かめが任意にした指摘は、review は、必須かどうかを添えて、確かめの後に判定の AI へ渡す

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"},{"file":"app/a.rb","line":1,"text":"名前が曖昧"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"2 が入る","trace":[{"file":"app/a.rb","line":1,"quote":"x = 2"}],"reason":"壊れる","required":true},{"finding":"F2","scene":"","trace":[],"reason":"起きない","required":false}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -o '"id":"F[0-9]","by":"first","file":"app/a.rb","line":1,"text":"[^"]*","required":[a-z]*' ../ai/judge.prompt
"id":"F1","by":"first","file":"app/a.rb","line":1,"text":"空が通る","required":true
"id":"F2","by":"first","file":"app/a.rb","line":1,"text":"名前が曖昧","required":false
```

## 差分が大きいと、review は、差分をファイル単位で分け、初見と敵対的の読みを、部分ごとに呼ぶ

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
```

```console
$ head -c 15000 /dev/zero | tr '\0' x > app/big1.rb
$ head -c 15000 /dev/zero | tr '\0' y > app/big2.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -o '"id":"F[0-9]","by":"[a-z]*"' ../result.json
"id":"F1","by":"first"
"id":"F2","by":"first"
$ grep -c '全 2 部のうちの' ../ai/first.prompt
1
$ grep -c '^diff --git' ../ai/first.prompt
1
```

## 分けた部分に収まる小さいファイルは、review は、新しい部分を作らず、前の部分に足す

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
```

```console
$ head -c 15000 /dev/zero | tr '\0' x > app/big1.rb
$ head -c 15000 /dev/zero | tr '\0' y > app/big2.rb
$ echo 'z = 1' > app/small.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -o '"id":"F[0-9]","by":"[a-z]*"' ../result.json
"id":"F1","by":"first"
"id":"F2","by":"first"
$ grep '^first' ../ai/calls.log | sort
first findings=0 diffs=1 small=no via=none
first findings=0 diffs=2 small=yes via=none
```

## 指摘が4件を超えると、review は、確かめを4件ごとに分けて呼ぶ

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"一"},{"file":"app/a.rb","line":1,"text":"二"},{"file":"app/a.rb","line":1,"text":"三"},{"file":"app/a.rb","line":1,"text":"四"},{"file":"app/a.rb","line":1,"text":"五"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"","trace":[],"reason":"起きない","required":false},{"finding":"F2","scene":"","trace":[],"reason":"起きない","required":false},{"finding":"F3","scene":"","trace":[],"reason":"起きない","required":false},{"finding":"F4","scene":"","trace":[],"reason":"起きない","required":false},{"finding":"F5","scene":"","trace":[],"reason":"起きない","required":false}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -o '"finding":"F5"' ../result.json
"finding":"F5"
$ grep '^confirm' ../ai/calls.log | sort
confirm findings=1 diffs=1 small=no via=none
confirm findings=4 diffs=1 small=no via=none
```

## CLAUDE_GO=1 の端末で review-plan を動かすと、review は、messages に thinking を足す

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
```

```console
$ review-plan ../plan.yml
pass
$ cat $HOME/via
proxy
$ cat $HOME/upstream.log
POST /v1/messages thinking=disabled authorization=yes x-opencode-session=yes
```

```状態
コミット済み  app/a.rb  x = 1\n
上流  TLS
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
```

```console
$ review-plan ../plan.yml
pass
$ cat $HOME/upstream.log
POST /v1/messages thinking=disabled authorization=yes x-opencode-session=yes
```

## CLAUDE_GO=1 の端末で review を動かすと、review は、すべての AI の呼び出しに thinking を足す

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
```

```console
$ review --plan ../plan.yml --criteria ../criteria.yml
pass
$ grep -c 'thinking=disabled authorization=yes x-opencode-session=yes' $HOME/upstream.log
3
```

## messages 以外のパスを呼ばれると、review は、本文を変えずに上流へ通す

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
素通し
```

```console
$ review-plan ../plan.yml
pass
$ cat $HOME/upstream.log
POST /v1/other body={"messages":[{"role":"user","content":"素通し"}]} authorization=yes x-opencode-session=yes
```

## measure で review と結び付けを呼ぶと、review は、どちらの claude -p にも thinking を足す

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
環境  MEASURE_AI=なし
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true}]}
結び付け  {"matches":[{"finding":"F1","row":"A1"}]}
```

```console
$ printf 'A1\tapp/a.rb:1\t入力が空でも通る\t直すべき\t壊れる\n' > ../answers.tsv
$ echo 'x = 2' > app/a.rb
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --name demo
demo  <秒>  required 1 (hit 1, miss 0, hold 0, unlisted 0)  fix 1 (required 1, optional 0, missed 0)
total  miss 0/1 (0%)  missed 0/1 (0%)  max <秒>
$ grep -c 'thinking=disabled authorization=yes x-opencode-session=yes' $HOME/upstream.log
5
```

## MEASURE_AI と REVIEW_AI を渡すと、review は、プロキシを起動せず渡されたコマンドだけを使う

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=あり
環境  MEASURE_AI=あり
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true}]}
結び付け  {"matches":[{"finding":"F1","row":"A1"}]}
```

```console
$ printf 'A1\tapp/a.rb:1\t入力が空でも通る\t直すべき\t壊れる\n' > ../answers.tsv
$ echo 'x = 2' > app/a.rb
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --name demo
demo  <秒>  required 1 (hit 1, miss 0, hold 0, unlisted 0)  fix 1 (required 1, optional 0, missed 0)
total  miss 0/1 (0%)  missed 0/1 (0%)  max <秒>
$ test -s $HOME/upstream.log || echo no-requests
no-requests
$ grep '^match' ../ai/calls.log
match findings=1 diffs=0 small=no via=direct
$ grep -c 'via=direct' ../ai/calls.log
5
```

## CLAUDE_GO が無い端末では、review は、プロキシを起動せず claude -p を上流へ直接つなぐ

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  REVIEW_AI=なし
```

```console
$ review-plan ../plan.yml
pass
$ cat $HOME/via
direct
$ cat $HOME/upstream.log
POST /v1/messages thinking=none authorization=yes x-opencode-session=yes
```

## REVIEW_AI を渡すと、review は、プロキシを起動せず渡されたコマンドだけを使う

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=あり
```

```console
$ review-plan ../plan.yml
pass
$ test -s $HOME/upstream.log || echo no-requests
no-requests
```

## messages の本文に thinking を足せないと、review は、本文を変えずに上流へ通す

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
環境  FAKE_CLAUDE_BODY={broken
```

```console
$ review-plan ../plan.yml
pass
$ cat $HOME/upstream.log
POST /v1/messages body={broken authorization=yes x-opencode-session=yes
```

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
環境  FAKE_CLAUDE_BODY=[1,2]
```

```console
$ review-plan ../plan.yml
pass
$ cat $HOME/upstream.log
POST /v1/messages body=[1,2] authorization=yes x-opencode-session=yes
```

## messages への POST ではない呼び出しを、review は、本文を変えずに上流へ通す

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
環境  FAKE_CLAUDE_METHOD=PUT
環境  FAKE_CLAUDE_BODY={"messages":[]}
```

```console
$ review-plan ../plan.yml
pass
$ cat $HOME/upstream.log
PUT /v1/messages thinking=none authorization=yes x-opencode-session=yes
```


```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
環境  FAKE_CLAUDE_METHOD=GET
```

```console
$ review-plan ../plan.yml
pass
$ cat $HOME/upstream.log
GET /v1/messages body= authorization=yes x-opencode-session=yes
```
## messages へ chunked で POST されても、review は、thinking を足して上流へ通す

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
環境  FAKE_CLAUDE_CHUNKED=1
```

```console
$ review-plan ../plan.yml
pass
$ cat $HOME/upstream.log
POST /v1/messages thinking=disabled authorization=yes x-opencode-session=yes
```

## 上流につながらないと、review は、502 を返して失敗にする

```状態
コミット済み  app/a.rb  x = 1\n
上流なし
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
```

```console
$ review-plan ../plan.yml 2>/dev/null; echo $?
2
$ cat $HOME/upstream.code
502
```

## ANTHROPIC_BASE_URL が空なら、review は、プロキシを起動しない

```状態
コミット済み  app/a.rb  x = 1\n
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
```

```console
$ review-plan ../plan.yml
pass
$ test -e $HOME/proxy.port || echo no-proxy
no-proxy
```

## 確かめが別の部分の指摘を返すと、review は、渡した部分の指摘だけを残す

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"一"},{"file":"app/a.rb","line":1,"text":"二"},{"file":"app/a.rb","line":1,"text":"三"},{"file":"app/a.rb","line":1,"text":"四"},{"file":"app/a.rb","line":1,"text":"五"}]}
確かめ  {"decisions":[{"finding":"F2","scene":"","trace":[],"reason":"起きない","required":false},{"finding":"F5","scene":"","trace":[],"reason":"起きない","required":false}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -o '"finding":"F[0-9]"' ../result.json | sort
"finding":"F2"
"finding":"F5"
$ grep '^confirm' ../ai/calls.log | sort
confirm findings=1 diffs=1 small=no via=none
confirm findings=3 diffs=1 small=no via=none
confirm findings=4 diffs=1 small=no via=none
```

## 上流の URL が読めないか http(s) でないと、review は終了コード 2、measure は終了コード 1 で理由を出して終わる

```状態
コミット済み  app/a.rb  x = 1\n
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
環境  ANTHROPIC_BASE_URL=http://[bad
```

```console
$ review-plan ../plan.yml 2>&1; echo $?
review-plan: ANTHROPIC_BASE_URL is not a valid URL
2
$ test -e $HOME/proxy.port || echo no-proxy
no-proxy
```

```状態
コミット済み  app/a.rb  x = 1\n
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
環境  ANTHROPIC_BASE_URL=ftp://127.0.0.1:1
```

```console
$ review-plan ../plan.yml 2>&1; echo $?
review-plan: ANTHROPIC_BASE_URL must be an http or https URL
2
$ test -e $HOME/proxy.port || echo no-proxy
no-proxy
```


```状態
コミット済み  app/a.rb  x = 1\n
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
環境  MEASURE_AI=なし
環境  ANTHROPIC_BASE_URL=ftp://127.0.0.1:1
```

```console
$ printf 'A1\tapp/a.rb:1\t入力が空でも通る\t直すべき\t壊れる\n' > ../answers.tsv
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --name demo
measure: ANTHROPIC_BASE_URL must be an http or https URL
(exit 1)
```
## review と review-plan が終わると、review は、起動したプロキシのポートを閉じる

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
```

```console
$ review --plan ../plan.yml --criteria ../criteria.yml
pass
$ port-state $HOME/proxy.port
closed
```

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
```

```console
$ review-plan ../plan.yml
pass
$ port-state $HOME/proxy.port
closed
```

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
遅い  計画
```

```console
$ review-plan ../plan.yml 2>/dev/null; echo $?
2
$ port-state $HOME/proxy.port
closed
```

```状態
コミット済み  app/a.rb  x = 1\n
上流
環境  CLAUDE_GO=1
環境  REVIEW_AI=なし
失敗  計画
```

```console
$ review-plan ../plan.yml 2>/dev/null; echo $?
2
$ port-state $HOME/proxy.port
closed
```

## 確かめの答えに無い指摘があると、review は、答えに無い指摘だけを1回だけ聞き直す

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"},{"file":"app/a.rb","line":1,"text":"名前が曖昧"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"","trace":[],"reason":"起きない","required":false}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -o '"finding":"F[0-9]*"' ../result.json
"finding":"F1"
$ grep -c '名前が曖昧' ../ai/confirm.prompt
1
$ grep -c '空が通る' ../ai/confirm.prompt || true
0
```

## 答えが形を決めた出力だと、review は、structured_output の中身を読む

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"type":"result","structured_output":{"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}}
確かめ  {"decisions":[{"finding":"F1","scene":"","trace":[],"reason":"/\\A\\d/ と C:\\user に合う","required":false}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -o '"text":"[^"]*"\|"reason":"[^"]*"' ../result.json
"text":"空が通る"
"reason":"/\\A\\d/ と C:\\user に合う"
```

## AI に渡す指示文に、review は、役ごとの答えの形を JSON Schema で付ける

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -A2 '^## 出力の形' ../ai/first.prompt | grep -c '"findings"'
1
$ grep -A2 '^## 出力の形' ../ai/judge.prompt | grep -c '"items"'
1
```

## 判定の AI への指示文に、review は、不合格の項目に必須の指摘の id を findings に並べる決まりを入れる

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml > /dev/null
$ grep -c '必須の指摘の id を findings に並べる' ../ai/judge.prompt
1
```

## 答えの JSON の前に文があると、review は、読まずに理由を出して失敗で終わる

```状態
コミット済み  app/a.rb  x = 1\n
初見  まとめます。\n{"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml
review: AI output is not JSON: まとめます。
{"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
(exit 2)
```

## 基準の項目の role が AI の受け持ちを決め、review は、検査と hook の項目を AI の判定に出さない

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml > /dev/null
$ grep -A2 '^## 受け持ちの確認項目' ../ai/first.prompt | tail -1
- 目的を満たしている
$ grep -A2 '^## 受け持ちの確認項目' ../ai/adversarial.prompt | tail -1
- 責務が分かれている
$ grep -c '検査で見る項目\|hook で見る項目' ../ai/judge.prompt || true
0
$ grep -c '目的を満たしている' ../ai/judge.prompt
1
```

## 確認項目が全部合格で必須の指摘が無く、捨てた不合格も無いと、review は、pass の1行を出して終了コード0で終わる

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml
pass
```

## 指摘の付かない不合格があると、review は、捨てた行を出し、ほかに問題が無ければ pass で終わる

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"意図が読めない"}]}
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":false,"evidence":{"file":"app/a.rb","line":1},"findings":["F1"]},{"criterion":"変更しやすい","item":"責務が分かれている","pass":false,"evidence":{"file":"app/a.rb","line":1}}]}
確かめ  {"decisions":[{"finding":"F1","scene":"","trace":[],"reason":"起きない","required":false}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json
指摘の無い不合格を捨てた: 価値がある / 目的を満たしている
指摘の無い不合格を捨てた: 変更しやすい / 責務が分かれている
pass
$ grep -o '"pass":false' ../result.json
"pass":false
"pass":false
```

## 不合格の findings に、指摘に無い id か必須でない id があると、review は、不合格を捨てる

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"意図が読めない"},{"file":"app/a.rb","line":1,"text":"名前が曖昧"}]}
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":false,"evidence":{"file":"app/a.rb","line":1},"findings":["F1"]},{"criterion":"変更しやすい","item":"責務が分かれている","pass":false,"evidence":{"file":"app/a.rb","line":1},"findings":["F9"]}]}
確かめ  {"decisions":[{"finding":"F1","scene":"","trace":[],"reason":"起きない","required":false},{"finding":"F2","scene":"2 が入る","trace":[{"file":"app/a.rb","line":1,"quote":"x = 2"}],"reason":"目的に反する","required":true},{"finding":"F9","scene":"2 が入る","trace":[{"file":"app/a.rb","line":1,"quote":"x = 2"}],"reason":"消える","required":true}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml > ../verdict.txt; echo $?
1
$ cat ../verdict.txt
指摘の無い不合格を捨てた: 価値がある / 目的を満たしている
指摘の無い不合格を捨てた: 変更しやすい / 責務が分かれている
required finding: F2 (app/a.rb:1) 名前が曖昧 (目的に反する)
```

## 判定の pass が true でも false でも無いと、review は、問題を1件1行で出して終了コード1で終わる

```状態
コミット済み  app/a.rb  x = 1\n
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":"no","evidence":{"file":"app/a.rb","line":1}},{"criterion":"変更しやすい","item":"責務が分かれている","evidence":{"file":"app/a.rb","line":1}}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml > ../verdict.txt; echo $?
1
$ cat ../verdict.txt
item failed: 価値がある / 目的を満たしている
item failed: 変更しやすい / 責務が分かれている
```

## 必須の指摘の付いた不合格か、必須の指摘があると、review は、問題を1件1行で出して終了コード1で終わる

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"意図が読めない"}]}
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":false,"evidence":{"file":"app/a.rb","line":1},"findings":["F1"]},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"file":"app/a.rb","line":1}}]}
確かめ  {"decisions":[{"finding":"F1","scene":"2 が入る","trace":[{"file":"app/a.rb","line":1,"quote":"x = 2"}],"reason":"目的に反する","required":true}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml > ../verdict.txt; echo $?
1
$ cat ../verdict.txt
item failed: 価値がある / 目的を満たしている
required finding: F1 (app/a.rb:1) 意図が読めない (目的に反する)
```

## 確認項目が判定に無いか、根拠の行が無いか、指摘に判定が無いと、review は、1件1行で出して終了コード1で終わる

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.rb","line":99}}]}
確かめ  {"decisions":[]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml > ../verdict.txt; echo $?
1
$ cat ../verdict.txt
item evidence not verified: 価値がある / 目的を満たしている
item missing from the judgement: 変更しやすい / 責務が分かれている
finding has no decision: F1 (app/a.rb:1)
```

## 判定の根拠の check が検査の一覧に無くても、review は、file と line が実在すれば、根拠を確かめたとする

```状態
コミット済み  app/a.rb  x = 1\n
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.rb","line":1,"check":"a.rb が1行になった"}},{"criterion":"変更しやすい","item":"責務が分かれている","pass":true,"evidence":{"check":"どの検査にも無い文"}}]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml > ../verdict.txt; echo $?
1
$ cat ../verdict.txt
item evidence not verified: 変更しやすい / 責務が分かれている
```

## 判定の出力に確認項目が欠けていても、review は、補わずに出す

```状態
コミット済み  app/a.rb  x = 1\n
判定  {"items":[{"criterion":"価値がある","item":"目的を満たしている","pass":true,"evidence":{"file":"app/a.rb","line":1}}],"decisions":[]}
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ cat ../result.json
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
$ GATE_FILES=app/b.rb review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
$ grep -c '^diff --git' ../ai/first.prompt
1
$ grep -c 'app/a.rb' ../ai/judge.prompt || true
0
```

## GATE_CHECKS があるとき、review は、成功した検査として判定に伝える

`GATE_CHECKS` は、環境変数。成功した検査のコマンドを1行に1つで並べる場合

```console
$ echo 'x = 2' > app/a.rb
$ GATE_CHECKS=harness/doctor review --plan ../plan.yml --criteria ../criteria.yml --save-result ../result.json > /dev/null || true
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
$ review --plan ../plan.yml --criteria ../criteria.yml
review: AI call failed (<場所>/bin/fake-ai): boom
(exit 2)
```

## AI の呼び出しが時間内に終わらないと、review は、時間切れを標準エラー出力に出して失敗で終わる

```状態
コミット済み  app/a.rb  x = 1\n
遅い  初見
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml
review: AI call did not finish in 1s (<場所>/bin/fake-ai)
(exit 2)
```

## 時間切れを確かめない例では、review は、measure の呼び出しも含めて偽物の AI を60秒で打ち切る

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true}]}
結び付け  {"matches":[{"finding":"F1","row":"A1"}]}
```

```console
$ printf 'A1\tapp/a.rb:1\t入力が空でも通る\t直すべき\t壊れる\n' > ../answers.tsv
$ echo 'x = 2' > app/a.rb
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --name demo
demo  <秒>  required 1 (hit 1, miss 0, hold 0, unlisted 0)  fix 1 (required 1, optional 0, missed 0)
total  miss 0/1 (0%)  missed 0/1 (0%)  max <秒>
$ sort -u ../ai/timeouts.log
adversarial review=60 measure=60
confirm review=60 measure=60
first review=60 measure=60
judge review=60 measure=60
match review=60 measure=60
```

## AI の出力が JSON でないと、review は、出力の頭を標準エラー出力に出して失敗で終わる

```状態
コミット済み  app/a.rb  x = 1\n
判定  合格です
```

```console
$ echo 'x = 2' > app/a.rb
$ review --plan ../plan.yml --criteria ../criteria.yml
review: AI output is not JSON: 合格です
(exit 2)
```

## 計画か基準のファイルが無いと、review は、AI を呼ばずに、無いファイルを標準エラー出力に出して失敗で終わる

```console
$ review --plan ../none.md --criteria ../criteria.yml
review: no such file: ../none.md
(exit 2)
```

## 基準のファイルが YAML として読めないか、基準の形でないと、review は、AI を呼ばずに理由を標準エラー出力に出して失敗で終わる

```console
$ echo 'criteria: [' > ../broken.yml
$ review --plan ../plan.yml --criteria ../broken.yml 2>&1 | grep -o '^review: cannot read the criteria file: not valid YAML'
review: cannot read the criteria file: not valid YAML
$ echo 'title: なし' > ../shapeless.yml
$ review --plan ../plan.yml --criteria ../shapeless.yml
review: cannot read the criteria file: wrong shape at criteria
(exit 2)
```

## 計画を読ませると、review は、必須の指摘を1件1行で出し、無ければ pass と出す

`review-plan <計画のファイル>` を、リポジトリのフォルダで打つと、AI を1回呼ぶ。指摘の場所は、計画の欄の名前と、箇条書きの何番目か。必須の指摘が、引いた計画の文かファイルの場所（evidence）を持つ場合

```状態
コミット済み  app/a.rb  x = 1\n
計画  {"findings":[{"place":"仕様 2","text":"目的の延滞が長い順と仕様の期限の古い順が食い違う","required":true,"reason":"目的と仕様の食い違い","evidence":"計画 目的・仕様 2"},{"place":"範囲（足す）","text":"app/b.rb を変える","required":false,"reason":"好み"}]}
```

```console
$ review-plan ../plan.yml > ../verdict.txt; echo $?
1
$ cat ../verdict.txt
required finding: F1 (仕様 2) 目的の延滞が長い順と仕様の期限の古い順が食い違う (目的と仕様の食い違い)
```

## --save-result を渡すと、review は、指摘に id と計画の場所を付け、必須か任意かを分けた JSON を渡したファイルに書く

```状態
コミット済み  app/a.rb  x = 1\n
計画  {"findings":[{"place":"仕様 2","text":"目的の延滞が長い順と仕様の期限の古い順が食い違う","required":true,"reason":"目的と仕様の食い違い","evidence":"計画 目的・仕様 2"},{"place":"範囲（足す）","text":"app/b.rb を変える","required":false,"reason":"好み"}]}
```

```console
$ review-plan ../plan.yml --save-result ../record.json > /dev/null || true
$ cat ../record.json
{"findings":[{"id":"F1","place":"仕様 2","text":"目的の延滞が長い順と仕様の期限の古い順が食い違う"},{"id":"F2","place":"範囲（足す）","text":"app/b.rb を変える"}],"decisions":[{"finding":"F1","required":true,"reason":"目的と仕様の食い違い"},{"finding":"F2","required":false,"reason":"好み"}]}
```

## 細部の指摘だけだと、review は、pass と出して任意のままにする

```状態
コミット済み  app/a.rb  x = 1\n
計画  {"findings":[{"place":"仕様 2","text":"境界の値が決まっていない","required":false,"reason":"細部","evidence":"計画 仕様 2"}]}
```

```console
$ review-plan ../plan.yml --save-result ../record.json
pass
$ cat ../record.json
{"findings":[{"id":"F1","place":"仕様 2","text":"境界の値が決まっていない"}],"decisions":[{"finding":"F1","required":false,"reason":"細部"}]}
```

## 計画のレビューの指示文に、review は、必須にする4つの方向と、細部を任意にする決まりを入れる

```console
$ review-plan ../plan.yml > /dev/null
$ grep -A5 '^見るのは、方向の誤りだけ' ../ai/plan.prompt | grep -c '^- '
4
$ grep -c '細部が決まっていないという指摘は、required を false' ../ai/plan.prompt
1
```

## 必須とした指摘に引いた物が無いと、review は、任意にして理由に書く

```状態
コミット済み  app/a.rb  x = 1\n
計画  {"findings":[{"place":"設計方針 1","text":"決まりと違う","required":true,"reason":"違う"}]}
```

```console
$ review-plan ../plan.yml --save-result ../record.json
pass
$ cat ../record.json
{"findings":[{"id":"F1","place":"設計方針 1","text":"決まりと違う"}],"decisions":[{"finding":"F1","required":false,"reason":"made optional: no evidence shown. 違う"}]}
```

## 計画のファイルが無いか、AI が失敗するか、答えが JSON でないと、review は、理由を標準エラー出力に出して終了コード2で終わる

```状態
コミット済み  app/a.rb  x = 1\n
失敗  計画
```

```console
$ review-plan ../none.md
review-plan: no such file: ../none.md
(exit 2)
$ review-plan ../plan.yml
review-plan: AI call failed (<場所>/bin/fake-ai): boom
(exit 2)
```

## 保存先に書けないか、計画が読めないか、待つ秒数が数でないと、review は、理由を標準エラー出力に出して終了コード2で終わる

終了コード1は「必須の指摘がある」の意味なので、実行できなかった時に1を返さない。review と review-plan のどちらでも同じに2で終わる場合

```状態
コミット済み  app/a.rb  x = 1\n
```

```console
$ review --plan ../plan.yml --criteria ../criteria.yml --save-result ../no/such/result.json
review: No such file or directory @ rb_sysopen - ../no/such/result.json
(exit 2)
$ review-plan ../plan.yml --save-result ../no/such/record.json
review-plan: No such file or directory @ rb_sysopen - ../no/such/record.json
(exit 2)
$ chmod 000 ../plan.yml
$ review-plan ../plan.yml
review-plan: Permission denied @ rb_sysopen - ../plan.yml
(exit 2)
$ chmod 644 ../plan.yml
$ REVIEW_AI_TIMEOUT_SECONDS=abc review-plan ../plan.yml
review-plan: invalid value for Float(): "abc"
(exit 2)
$ REVIEW_AI_TIMEOUT_SECONDS=abc review --plan ../plan.yml --criteria ../criteria.yml
review: invalid value for Float(): "abc"
(exit 2)
```

## 答えが JSON の配列や数値だと、review は、出力の頭を標準エラー出力に出して終了コード2で終わる

```状態
コミット済み  app/a.rb  x = 1\n
計画  [1,2]
```

```console
$ review-plan ../plan.yml
review-plan: AI output is not a JSON object: [1,2]
(exit 2)
```

## 見本を空のフォルダに広げると、review は、変更前をコミット済みにし、変更を作業フォルダに置いた git のリポジトリを作る

見本は `samples/<名前>/` にあり、変更（`change.diff`）、計画（`plan.yml`）、正解の一覧（`answers.tsv`）を持つ。変更前のファイル一式は、どの見本も `samples/base/` の1つを使う。広げた先に、正解の一覧は入らない場合

```console
$ measure --expand loans-fee ../out
$ git -C ../out status --short
 M lib/loan.rb
 M test/loan_test.rb
$ git -C ../out log --format=%s
initial
$ ls ../out
CLAUDE.md
docs
lib
plan.yml
test
```

## 見本の名前が無いか、広げる先が空のフォルダでないと、review は、理由を標準エラー出力に出して失敗で終わる

```console
$ measure --expand none ../out
measure: no such sample: none
(exit 1)
$ measure --expand loans-fee app
measure: not an empty folder: app
(exit 1)
```

## 計画の見本を広げると、review は、図書の貸出の見本を、変更なしのリポジトリとして計画と一緒に置く

計画の見本は `samples/plans/<名前>/` にあり、計画（`plan.yml`）と正解の一覧（`answers.tsv`）だけを持つ。リポジトリには `samples/base/` を使い、広げた先に正解の一覧は入らない場合

```console
$ measure --expand plans/active-list ../out
$ git -C ../out status --short
$ git -C ../out log --format=%s
initial
$ ls ../out
CLAUDE.md
docs
lib
plan.yml
test
```

## review は、見本の計画を、全部 plan.yml の正しい計画の形で持つ

正解の一覧がある見本のフォルダを全部調べ、plan.yml が無いか `tools/lib/plan.rb` の Plan が正しい計画と読めないものと、残っている plan.md を出す場合

```console
$ cd "$(dirname "$(readlink "$(command -v measure)")")" && /opt/homebrew/opt/ruby/bin/ruby -r../../lib/plan -e 'Dir["**/answers.tsv"].map { File.join(File.dirname(_1), "plan.yml") }.reject { File.file?(_1) && Plan.read(File.read(_1, encoding: "UTF-8")).valid? }.concat(Dir["**/plan.md"]).each { puts _1 }'
```

## 引数なしで見本を数えると、review は、見本ごとに1行を出し、--out を渡すと見本ごとの JSON を残す

リポジトリの見本の全部を一時フォルダに広げ、review を掛ける。1行は、名前、review の秒数、必須の指摘の数（その内訳は、当たり・外れ・保留の行の数と、正解に無い指摘の数）、「直すべき」の行の数（必須で出た・任意で出た・出なかった）の順。例では review が何も指摘しない場合

```console
$ measure --out ../kept | grep '^loans-fee'
loans-fee  <秒>  required 0 (hit 0, miss 0, hold 0, unlisted 0)  fix 1 (required 0, optional 0, missed 1)
$ ls ../kept | grep loans-fee
loans-fee.match.json
loans-fee.review.json
```

## --plans を渡すと、review は、計画の見本の全部に review-plan を掛け、同じ形の1行と合計を出す

計画の見本を1つずつ広げ、計画を review-plan に掛ける。指摘の場所は、ファイルと行でなく、計画の場所で並べる。例では review-plan が何も指摘しない場合

```console
$ measure --plans | grep -c 'required 0'
9
$ measure --plans | grep '^active-list'
active-list  <秒>  required 0 (hit 0, miss 0, hold 0, unlisted 0)  fix 0 (required 0, optional 0, missed 0)
$ measure --plans | grep '^days-left'
days-left  <秒>  required 0 (hit 0, miss 0, hold 0, unlisted 0)  fix 0 (required 0, optional 0, missed 0)
```

## 広げ済みのフォルダを渡すと、review は、指摘を正解の行に結び、当たり・外れ・見逃しと合計を出す

当たりは「直すべき」の行に結ばれた必須の指摘、外れは「直さなくてよい」か「問題ではない」の行に結ばれた必須の指摘。同じ行に結ばれた必須の指摘は、いくつあっても1と数える。見逃しは、必須で出なかった「直すべき」の行（任意で出た行も含む）。分け方が「迷う」の行に結ばれた必須の指摘は、保留と数え、割合に入れない。正解に無い必須の指摘は、合計の割合に入れず、名前・場所・文を並べる場合

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"},{"file":"app/a.rb","line":1,"text":"空の入力で壊れる"},{"file":"app/a.rb","line":1,"text":"名前が曖昧"},{"file":"app/a.rb","line":1,"text":"ログが無い"},{"file":"app/a.rb","line":1,"text":"変数が短い"},{"file":"app/a.rb","line":1,"text":"例外の扱い"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true},{"finding":"F2","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true},{"finding":"F3","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true},{"finding":"F4","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true},{"finding":"F5","scene":"","trace":[],"reason":"r","required":false},{"finding":"F6","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true}]}
結び付け  {"matches":[{"finding":"F1","row":"A1"},{"finding":"F2","row":"A1"},{"finding":"F3","row":"A2"},{"finding":"F4","row":null},{"finding":"F5","row":"A4"},{"finding":"F6","row":"A5"}]}
```

```console
$ printf 'A1\tapp/a.rb:1\t入力が空でも通る\t直すべき\t壊れる\nA2\tapp/a.rb:1\t名前\t直さなくてよい\t好み\nA3\tapp/a.rb:2\t上限が無い\t直すべき\t壊れる\nA4\tapp/a.rb:1\t変数名\t直すべき\t読みにくい\nA5\tapp/a.rb:1\t例外\t迷う\t好み\n' > ../answers.tsv
$ echo 'x = 2' > app/a.rb
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --name demo --out ../kept
demo  <秒>  required 5 (hit 1, miss 1, hold 1, unlisted 1)  fix 3 (required 1, optional 1, missed 1)
total  miss 1/2 (50%)  missed 2/3 (67%)  max <秒>
unlisted  demo  app/a.rb:1  ログが無い
```

## 残した結び付けのフォルダを渡すと、review は、review も AI も呼ばずに、同じ数を出す

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"},{"file":"app/a.rb","line":1,"text":"空の入力で壊れる"},{"file":"app/a.rb","line":1,"text":"名前が曖昧"},{"file":"app/a.rb","line":1,"text":"ログが無い"},{"file":"app/a.rb","line":1,"text":"変数が短い"},{"file":"app/a.rb","line":1,"text":"例外の扱い"}]}
確かめ  {"decisions":[{"finding":"F1","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true},{"finding":"F2","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true},{"finding":"F3","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true},{"finding":"F4","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true},{"finding":"F5","scene":"","trace":[],"reason":"r","required":false},{"finding":"F6","scene":"s","trace":[{"file":"app/a.rb","line":1,"quote":"x = 1"}],"reason":"r","required":true}]}
結び付け  {"matches":[{"finding":"F1","row":"A1"},{"finding":"F2","row":"A1"},{"finding":"F3","row":"A2"},{"finding":"F4","row":null},{"finding":"F5","row":"A4"},{"finding":"F6","row":"A5"}]}
```

```console
$ printf 'A1\tapp/a.rb:1\t入力が空でも通る\t直すべき\t壊れる\nA2\tapp/a.rb:1\t名前\t直さなくてよい\t好み\nA3\tapp/a.rb:2\t上限が無い\t直すべき\t壊れる\nA4\tapp/a.rb:1\t変数名\t直すべき\t読みにくい\nA5\tapp/a.rb:1\t例外\t迷う\t好み\n' > ../answers.tsv
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --name demo --out ../kept > /dev/null
$ measure --recount ../kept
demo  <秒>  required 5 (hit 1, miss 1, hold 1, unlisted 1)  fix 3 (required 1, optional 1, missed 1)
total  miss 1/2 (50%)  missed 2/3 (67%)  max <秒>
unlisted  demo  app/a.rb:1  ログが無い
```

## 結び付けの AI が失敗すると、review は、失敗した見本を標準エラー出力に出し、割合に入れず、失敗で終わる

```状態
コミット済み  app/a.rb  x = 1\n
初見  {"findings":[{"file":"app/a.rb","line":1,"text":"空が通る"}]}
失敗  結び付け
```

```console
$ printf 'A1\tapp/a.rb:1\t入力が空でも通る\t直すべき\t壊れる\n' > ../answers.tsv
$ echo 'x = 2' > app/a.rb
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --name demo
demo  failed: tie AI call failed (<場所>/bin/fake-ai): boom
(exit 1)
```

## 正解の一覧に、5列でない行か知らない分け方の行があると、review は、見本を失敗と出し、失敗で終わる

```console
$ printf 'A1\ta\tb\t直すべき\n' > ../answers.tsv
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --name demo
demo  failed: an answer row does not have the 5 columns id, place, problem, kind, reason: A1	a	b	直すべき
(exit 1)
$ printf 'A1\ta\tb\t好み\tc\n' > ../answers.tsv
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --name demo
demo  failed: unknown kind: 好み
(exit 1)
```

## --base と --files を渡すと、review は、比べる先のコミットから、並べたファイルの差分だけを AI に渡す

`--files` は、対象のファイルを1行に1つ書いたファイル。コミット済みの変更も数えられる場合

```状態
コミット済み  app/a.rb  x = 1\n
コミット済み  app/b.rb  y = 1\n
```

```console
$ echo 'x = 2' > app/a.rb
$ echo 'y = 2' > app/b.rb
$ git -c user.name=a -c user.email=a@example.com commit -qam second
$ printf 'app/b.rb\n' > ../files.txt
$ : > ../answers.tsv
$ measure --folder . --plan ../plan.yml --answers ../answers.tsv --base HEAD~1 --files ../files.txt --name demo
demo  <秒>  required 0 (hit 0, miss 0, hold 0, unlisted 0)  fix 0 (required 0, optional 0, missed 0)
total  miss 0/0  missed 0/0  max <秒>
$ grep -c '^diff --git' ../ai/first.prompt
1
```

## 使い方を聞かれると、review は、何をする道具かを1行目に出す

```console
$ check-comments --help | head -1
check-comments - list the comments added since HEAD in this folder's git changes
$ measure --help | head -1
measure - run review on the samples, tie each finding to a row of the answers, and count hits and misses
$ review --help | head -1
review - read the git changes of this folder as a first-time reviewer and an adversarial reviewer, then judge them against the acceptance criteria
```
