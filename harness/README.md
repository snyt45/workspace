# ハーネス

![ハーネスのアーキテクチャ](architecture.svg)

AI モデルそのものではなく、その外側で動く枠組み。AI が作るコードや文書（成果物）を、4つの基準（信用できる・価値がある・変更しやすい・理解しやすい）に届かせる。中心は `gate` コマンドで、1つの計画について、開く・確かめる・コミットする・取り込むを、決まった順にだけ進める。

用語。lead はユーザーと話し、作業を分けて渡す AI。worker は渡された計画1つを作る AI。ユーザーが話す相手は lead だけ。worktree は、作業ごとに作る git の作業場所（`wt` で作る）。計画や差分のレビューで出る「必須の指摘」は、直さないと通らない指摘で、「任意の指摘」は直さなくても通る指摘。

![gate の仕組み](gate.svg)

## 成果物が基準に届くまで

1. 計画を開く: lead が計画を書き、`wt` で worktree を作って worker に渡す。worker がその worktree で `gate start <計画.yml>` を打つ。計画は YAML（title・purpose・spec・scope・design）で、書き方は [write-plan](skills/write-plan) にある。`gate start` が、計画を [review-plan](tools/review/review-plan)（tools/review のコマンド）に読ませ、必須の指摘があれば開かない
2. 作る: worker が worktree で作る。check が落ちたら、worker が直して打ち直す
3. 確かめる（worker が）: `gate check`。計画の title・purpose・spec が開いた時のままか（scope と design を変えても落ちず、変わったと知らせるだけ）、範囲（scope）の外を触っていないか、検査の表が通るかを順に見て、最後に [review](tools/review) が基準に照らす。検査の表は、どのリポジトリにも当てる `tools/gate/checks` と、リポジトリ直下の `.gate`。`.gate` は1行1つで、`glob コマンド` の行が検査、`@merge コマンド` と `@cleanup コマンド` の行が取り込みの手順。review の不合格が合計3回になると、次の check を断る。不合格の数は計画の title・purpose・spec の組ごとに数えるので、そのどれかを直して `gate abort` してから `gate start` で開き直すと、0 から数え直しになる
4. 承認してコミットする: worker が lead に報告し、lead がユーザーに差分を見せて承認をもらう。承認の後に lead が、その worktree で `gate ok` を打つと、check が通した差分だけがコミットされ、gate が閉じる
5. 取り込む: `.dotfiles` のように、main の作業場所の `.gate` に `@merge` の行があるリポジトリでは、続けて lead が main の作業場所で `gate merge <ブランチ>` を打つ。`gate merge` は次の順に進む。
   1. ブランチの worktree の gate が閉じている・未コミットが無い・main より先のコミットがある、の3つを確かめる
   2. ブランチを main に載せ直す（rebase）
   3. `@merge` の行を上から順に、ブランチの worktree で流す
   4. main に ff-only で取り込む
   5. `@cleanup` の行を、main の作業場所で、ブランチの名前を末尾に付けて流す

   `.dotfiles` の `.gate` は、`@merge` が `harness/test/run`・`harness/test/limits`・`scripts/run_tests.rb`、`@cleanup` が `wt rm`。取り込み（4）より前の段で落ちたら、取り込まずに止まる。`@cleanup` で落ちた時は取り込み済みで、worktree が残る。どちらも出力を `merge.log` に残す。取り込み前に落ちた時は、直す作業を新しい計画で `gate start` から始め、`gate ok` の後にもう一度 `gate merge` を打つ。`gate merge` は、`@merge` と `@cleanup` の行を取り込む先の作業場所（`gate merge` を打った所）の `.gate` から読むので、ブランチの `.gate` に `@merge` の行が無くても取り込める
6. `@merge` の行が無いリポジトリでは、lead がユーザーに push の承認をもらい、push して PR にする

guardrails（一覧は「部品」）は、操作の直前や返事の直前に自動で動く。コミットが gate を通らなければ止める。本番を指すコマンドと一括削除、秘密情報と社内の言葉は止める（打ち直しても通さない）。根拠のない完了報告は差し戻す。足したコメントは、止めずに知らせる。作業の記録は共通の git フォルダ（`git rev-parse --git-common-dir`）の `gate/log.jsonl` に残り、`gate log` で読める。

## 受け入れ基準

4つの基準を確認項目に分けた物が受け入れ基準で、review はこれで合否を決める。必須の指摘が1つでもあるか、必須か任意かが決まっていない指摘がある時は不合格。確認項目は [acceptance-criteria.yml](acceptance-criteria.yml) に、合格の決め方は [review](tools/review) にある。コードや文章の細かい基準は、design-principles・writing-rules・terminal-output・nihongo のスキルが持つ。

## レビュー

![review の流れ](review-flow.svg)

[review](tools/review) は、差分を2つのレビュー（説明できない所を探す初見レビューと、壊れる入力を探す敵対的レビュー）に同時に読ませ、その指摘を、指摘を確かめる役（コードを引用してたどり、必須か任意かを決める）に渡す。必須の指摘も、必須か任意かが決まっていない指摘も無ければ通る。review と review-plan は、既定では Claude（Max プラン）の `claude -p` で動き、別のサービスに向ける環境変数は AI に渡さない。環境変数 `REVIEW_AI` にコマンドを入れると、そのコマンドで動く。

## 部品

skills と tools は、それぞれ単体でも使える。

- skills: AI が読んで従う手順と基準。`claude/.claude/skills/<名前>` からここへのリンクで Claude に見える
- tools: 人も AI も打つコマンド。`bin/bin/<名前>` からここへのリンクで打てる
- guardrails: 操作の直前や返事の直前に自動で動く判定（hook）
- test: ハーネス自身のテストの仕組み（次の節）
- lib（`tools/lib`、`guardrails/lib`）: 部品が共有する Ruby

skills:

- [lead](skills/lead): 作業を分けて worker に渡し、報告をまとめてユーザーに返す
- [write-plan](skills/write-plan): 計画を書いて止まり、決めることを聞く
- [prototype](skills/prototype): 方向が決まっていない時に、小さな案を並べて比べる
- [write-doc](skills/write-doc): 読み物を workflow で作る
- [code-evidence](skills/code-evidence): コードの今の挙動を、根拠付きで残す
- [teach](skills/teach): 理解して定着するように教える
- [design-principles](skills/design-principles): 設計とコードレビューの基準
- [writing-rules](skills/writing-rules): 文章と情報設計の基準
- [terminal-output](skills/terminal-output): 端末に出す文の決まり
- [nihongo](skills/nihongo): 日本語の文の書き方（外から取り込んだ物）

tools:

- [gate](tools/gate): 計画1つで開き、確かめて、承認して取り込む
- [review](tools/review): 差分が基準に合うかを調べ、合否を決める
- [wt](tools/wt): worktree を作る・消す・並べる。サーバーの起動と停止も持つ
- [peek-agent](tools/peek-agent): 別の space の claude の端末を、このペインに映す
- [agent-files](tools/agent-files): AI が見せたファイルの一覧から選んで開く
- [terminal-output](tools/terminal-output): 端末に日本語を出す足した行を見つける

guardrails:

- [command](guardrails/command): 本番を指すコマンドや一括削除を止める
- [comment](guardrails/comment): 足したコメントを知らせる
- [commit](guardrails/commit): gate を通らないコミットを止める
- [confidential](guardrails/confidential): 秘密情報と社内の言葉を止める
- [reply](guardrails/reply): 報告に根拠があるかを見る

## ハーネス自身を守る

部品の品質がハーネスの品質を決めるので、部品は仕様を先に置いて守る。

![ハーネスのテスト](test-strategy.svg)

テストが自動で流れるのは、gate check と、`.dotfiles` の gate merge の2つの場面だけ。

- 部品ごとの仕様は、部品のフォルダの `*_spec.rb`（RSpec）。`requirement` に規則の文を、`it` に例を書く。文の形は `harness/test/requirement_sentence.rb` が検査する
- `harness/test/run` が全部品の仕様を流す。部品を渡せばその部品だけ、`--changed` なら変わった部品だけ流す。gate check は `.gate` からこれを呼ぶ
- 部品ごとの使命と量の上限は `parts.yml`。上限は `harness/test/limits` が守り、変えるコミットは `parts.yml` だけにする
