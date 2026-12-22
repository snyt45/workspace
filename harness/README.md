# ハーネス

![ハーネスのアーキテクチャ](architecture.svg)

モデルの外で動く枠組み。AI が作るコードや文書（成果物）を、4つの基準（信用できる・価値がある・変更しやすい・理解しやすい）に届かせる。中心は gate で、計画を開いてから、確かめて、承認して取り込むまでの一本のレールになる。

## 成果物が基準に届くまで

1. 計画を渡して開く: `gate start <計画.yml>`。計画は YAML（title・purpose・scope・spec・design）で、書き方は [write-plan](skills/write-plan) にある。計画は、いつも [review-plan](tools/review) に読ませ、必須の指摘があれば開かない
2. 作る: lead が計画のファイル1つを worker に渡す。ユーザーとやり取りするのは lead だけ
3. 確かめる: `gate check`。範囲の外を触っていないか、検査の表（どのリポジトリにも当てる `tools/gate/checks` と、リポジトリの `.gate`）が通るかを見て、通ったあとに [review](tools/review) が基準に照らす。不合格が3回になると check を断り、計画から見直す
4. 承認して取り込む: ユーザーが差分を見て承認する。承認の後は `gate ok` でコミットする。main の作業場所の `.gate` に `@merge コマンド` の行があるリポジトリでは、続けて `gate merge <枝>` が、main の作業場所の枝に載せ直して、`@merge` の行を枝の worktree で書いた順に流し、通れば取り込んで、`@cleanup` の行を末尾に枝の名前を付けて流す（`.dotfiles` は `harness/test/run`・`scripts/run_tests.rb`・`wt rm`）。`gate merge` は、枝の worktree の gate が開いている間は止まる。`@merge` と `@cleanup` の行は取り込む先の `.gate` から読み、枝の `.gate` に `@merge` の行が無くても取り込める。`@merge` の行が無いリポジトリでは、push の承認をもらって PR にする

途中の操作は [guardrails](guardrails) が自動で止める。コミットは gate を通す、本番を指すコマンドや秘密情報は、打ち直しても通さない、根拠のない完了報告は差し戻す。作業の記録は共通の git フォルダ（`git rev-parse --git-common-dir`）の `gate/log.jsonl` に残り、`gate log` で読める。

## 受け入れ基準

基準ごとの確認項目は [acceptance-criteria.yml](acceptance-criteria.yml) に、合格の決め方は [review](tools/review) にある。コードや文章の細かい基準は、design-principles・writing-rules・terminal-output・nihongo のスキルが持つ。

## レビュー

[review](tools/review) は、差分を2つのレビュー（初見レビューと敵対的レビュー）に同時に読ませ、その指摘を確かめの役に渡す。確かめが必須にした指摘が無ければ通る。review と review-plan は、どの作業者から呼んでも Claude（Max）で動き、Go に向ける環境変数は AI に渡さない。`REVIEW_AI` を渡した時は、そのコマンドを使う。

## 部品

どの部品も単体で使える。

- skills: AI が読んで従う手順と基準。`claude/.claude/skills/<名前>` からここへのリンクで Claude に見える
- tools: 人も AI も打つコマンド。`bin/bin/<名前>` からここへのリンクで打てる
- guardrails: 操作の直前や返事の直前に自動で動く判定（hook）
- test: ハーネス自身のテストの仕組み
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

- 部品ごとの仕様は、部品のフォルダの `*_spec.rb`（RSpec）。`requirement` に規則の文を、`it` に例を書く。文の形は `harness/test/requirement_sentence.rb` が検査する
- `harness/test/run` が全部品の仕様を流す。部品を渡せばその部品だけ、`--changed` なら変わった部品だけ流す。gate check は `.gate` からこれを呼ぶ
- 部品ごとの使命と量の上限は `parts.yml`。上限は `harness/test/limits` が守り、変えるコミットは `parts.yml` だけにする
