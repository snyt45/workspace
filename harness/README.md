# ハーネス

![ハーネスのアーキテクチャ](architecture.svg)

モデルの外で動く枠組み。AI が作るコードや文書（成果物）を、4つの基準（信用できる・価値がある・変更しやすい・理解しやすい）に届かせる。中心は gate で、計画を開いてから、確かめて、コミットするまでの一本のレールになる。

## 成果物が基準に届くまで

1. 計画を渡して開く: `gate start <計画.yml>`。計画は YAML（title・purpose・scope・spec・design）で、書き方は [write-plan](skills/write-plan) にある。計画は、いつも [review-plan](tools/review) に読ませ、必須の指摘があれば開かない
2. 作る: lead が計画のファイル1つを worker に渡す。ユーザーとやり取りするのは lead だけ
3. 確かめる: `gate check`。範囲の外を触っていないか、検査の表（どのリポジトリにも当てる `tools/gate/checks` と、リポジトリの `.gate`）が通るかを見て、通ったあとに [review](tools/review) が基準に照らす。不合格が3回になると check を断り、計画から見直す
4. 承認する: ユーザーが差分を見て承認すると、`gate ok` が、見せた差分と同じ物だけをコミットする

途中の操作は [guardrails](guardrails) が自動で止める。コミットは gate を通す、本番を指すコマンドや秘密情報は、打ち直しても通さない、根拠のない完了報告は差し戻す。作業の記録は `.git/gate/log.jsonl` に残り、`gate log` で読める。

## 受け入れ基準

基準ごとの確認項目は [acceptance-criteria.yml](acceptance-criteria.yml) に、合格の決め方は [review](tools/review) にある。コードや文章の細かい基準は次のスキルが持つ。

- [design-principles](skills/design-principles): 設計とコードレビューの基準
- [writing-rules](skills/writing-rules): 文章と情報設計の基準
- [terminal-output](skills/terminal-output): 端末に出す文の決まり
- [nihongo](skills/nihongo): 日本語の文の書き方（外から取り込んだ物）

## 部品

どの部品も単体で使える。

- skills: AI が読んで従う手順と基準。`claude/.claude/skills/<名前>` からここへのリンクで Claude に見える
- tools: 人も AI も打つコマンド。`bin/bin/<名前>` からここへのリンクで打てる
- guardrails: 操作の直前や返事の直前に自動で動く判定（hook）
- test: ハーネス自身のテストの仕組み
- lib（`tools/lib`、`guardrails/lib`）: 部品が共有する Ruby

進行管理:

- [lead](skills/lead): 作業を分けて worker に渡し、報告をまとめてユーザーに返す
- [write-plan](skills/write-plan): 計画を書いて止まり、決めることを聞く
- [prototype](skills/prototype): 方向が決まっていない時に、小さな案を並べて比べる
- [peek-agent](tools/peek-agent): 別の space の claude の端末を、このペインに映す

作業環境:

- [wt](tools/wt): worktree を作る・消す・並べる。サーバーの起動と停止も持つ

レビュー:

- [gate](tools/gate): 計画1つで開き、確かめて、コミットする
- [review](tools/review): 差分が基準に合うかを調べ、合否を決める

そのほか:

- [write-doc](skills/write-doc): 読み物を workflow で作る
- [code-evidence](skills/code-evidence): コードの今の挙動を、根拠付きで残す
- [teach](skills/teach): 理解して定着するように教える
- [agent-files](tools/agent-files): AI が見せたファイルの一覧から選んで開く

## ハーネス自身を守る

部品の品質がハーネスの品質を決めるので、部品は仕様を先に置いて守る。

- 部品ごとの仕様は、部品のフォルダの `*_spec.rb`（RSpec）。`requirement` に規則の文を、`it` に例を書く。文の形は `harness/test/requirement_sentence.rb` が検査する
- `harness/test/run` が全部品の仕様を流す。部品を渡せばその部品だけ、`--changed` なら変わった部品だけ流す。gate check は `.gate` からこれを呼ぶ
- review だけは、仕様を `spec.md` で持つ。規則の文と、打つコマンドと画面の例を書く。例はそのまま実行され、画面が違えば差分を出す。書き方は `harness/test/spec_md/spec_md.rb` が検査し、例は同じフォルダの `spec_md_world.rb` が実行する。始めの状態は `starting_state.rb` が作る
- 部品ごとの使命と量の上限は `parts.yml`。上限は `harness/test/limits` が守り、変えるコミットは `parts.yml` だけにする
