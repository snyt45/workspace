# ハーネス

ハーネスは、AI モデルそのものではなく、その外側で動く枠組み。AI が作るコードや文書（成果物）を、4つの基準（信用できる・価値がある・変更しやすい・理解しやすい）に届かせる。中心は `gate` コマンドで、1つの計画について、開く・確かめる・コミットする・取り込むを、決まった順にだけ進める。

用語は次のとおり。

- lead: ユーザーと話し、作業を分けて渡す AI。ユーザーが話す相手は lead だけ
- worker（図では作業者とも書く）: 渡された計画1つを作る AI
- worktree: 作業ごとに分ける git の作業場所。`wt` で作る
- 必須の指摘と任意の指摘: 計画や差分のレビューで出る指摘。必須の指摘は直さないと通らず、任意の指摘は直さなくても通る

![ハーネスのアーキテクチャ](architecture.svg)

図の青は私（ユーザー）とその判断、灰は AI、緑は `gate` のコマンド、白は取り込み先、赤は操作を止めるか知らせる守り（実線が hook、破線が設定）。

![gate の仕組み](gate.svg)

## 成果物が基準に届くまで

番号は図の番号。7 の後は2つに分かれる。dotfiles と herdr-mods は main に直接入れ、仕事のリポジトリは PR にする（main の作業場所の `.gate` に `push` の `before` があれば main に直接、無ければ PR）。

1. 依頼する（ユーザー）
2. 計画を開く（lead）: 計画を書き、`gate plan` のレビューを通し、`gate start` で開いて worker に渡す
3. 作る（worker）
4. コアのコードを見る（ユーザー）: 仕事のリポジトリだけ。機能の判断が入っている所を、実物で ok する
5. 確かめる（worker）: `gate check` を通して、lead に報告する
6. コミットする（lead）: `gate ok` で、check が通した差分をコミットする
7. 実物を見る（ユーザー）: 仕事のリポジトリは、PR にしてよいかを決める。dotfiles の道で決めるのは、名前や見た目の方向、消すと戻せない物、権限・認証・設定の許可、費用が増える事が入る直しだけ

dotfiles の道:

8. main に入れる（lead）: `gate merge` で取り込み、worktree を消す
9. push を決める（ユーザー）: 1日1回、lead が点検を通して聞く（[push.md](skills/lead/push.md)）
10. push する（lead）

仕事のリポジトリの道:

8. push して PR にする（lead）

コマンドと `.gate` の書き方は `gate --help` と [gate](tools/gate) にある。

`gate merge` が落ちた時:

- main に入る前: コードを直す時は、worktree で新しい `gate plan` → `gate start` → `gate check` → `gate ok` の後に打ち直す
- 後片付け（main には入っている）: 原因を直して `wt rm <ブランチ>` を打つ

gate の外では、guardrails が操作の前後や返事の時に自動で動き、止めるか知らせる（中身は「部品」の表）。

## 受け入れ基準

![受け入れ基準の使われ方と守られ方](criteria-flow.svg)

確認項目の全文は [acceptance-criteria.yml](acceptance-criteria.yml) にある。コードや文章の細かい基準は、design-principles・project-goals・empirical-research・nihongo のスキルが持つ。差分のレビューは、リポジトリの一番上に `.review-criteria.yml` があれば、`replace:` の `from` と `to` の組で確認項目の文を置き換えて AI に渡す（`from` は acceptance-criteria.yml の文と同じ文）。`from` が共通の基準に無い時や形が違う時は、理由を出して失敗する。

## レビュー

![レビューの流れ](review-flow.svg)

合否の決め方と、レビューを動かす AI は、[review](tools/review) と [ask_ai.rb](tools/lib/ask_ai.rb) にある。

## 部品

- skills: AI が読んで従う手順と基準。リポジトリの `claude/.claude/skills/<名前>` にリンクがあり、Claude に見える
- tools: 人や AI が打つコマンドと、gate が呼ぶ部品。`bin/bin/<名前>` にリンクがある物は、名前で打てる
- guardrails: 操作の前後や返事の時に自動で動く判定（hook）。入口は `guardrails/hook`
- test: ハーネス自身のテストの仕組み（[ハーネス自身を守る](#ハーネス自身を守る)）
- lib（`tools/lib`、`guardrails/lib`）: 部品が共有する Ruby

skills:

- [lead](skills/lead): 作業を分けて worker に渡し、報告をまとめてユーザーに返す（lead の引き継ぎの handoff も持つ）
- [write-plan](skills/write-plan): 計画を書いて止まり、決めることを聞く
- [prototype](skills/prototype): 方向が決まっていない時に、小さな案を並べて比べる
- [write-doc](skills/write-doc): 読み物を workflow で作る
- [writing-rules](skills/writing-rules): PR の説明や議題などの型と、書いた物の検査
- [teach](skills/teach): 理解して定着するように教える
- [design-principles](skills/design-principles): コード・設定・文書・図・指示文を作る、直す、レビューする時の原則
- [project-goals](skills/project-goals): できた物の目標と、ユーザーに聞くこと
- [empirical-research](skills/empirical-research): 事実の扱いと確かめ方
- [nihongo](skills/nihongo): 日本語の文の書き方（外から取り込んだ物）

tools:

- [gate](tools/gate): 計画1つで開き、確かめて、コミットして取り込む
- [harness-trend](tools/harness-trend): 前と後の期間の数から、ハーネスが良くなっているかを判定する
- [review](tools/review): gate が呼ぶ、計画と差分のレビュー
- [wt](tools/wt): worktree を作る・消す・並べ、サーバーを起動・停止する
- [peek-agent](tools/peek-agent): 別の space の claude の端末を、このペインに映す
- [agent-files](tools/agent-files): AI が見せたファイルと報告を一覧から選んで開く（見せ方のスキル show-file も持つ）
- [talk](tools/talk): AI の報告と質問を、ユーザーが読めるページにして、報告の窓の置き場に書く

guardrails:

| 守り | 何を止めるか・知らせるか |
|---|---|
| [command](guardrails/command) | 本番を指すコマンド、適用や一括更新のコマンド、広すぎる削除を止める（書いたスクリプトのファイルを同じ命令で動かす時は、中身は追わない） |
| [commit](guardrails/commit) | gate を通さない直接の `git commit` を止め、main への push や gate ok していない中身の push は確認を出す |
| [confidential](guardrails/confidential) | 秘密情報か社内の言葉がある commit・push を止めるか知らせる |
| [reply](guardrails/reply) | lead の返事に書いた報告を報告の窓へ写し、報告の無い質問や talk が断った報告は1回だけ差し戻す |
| [away](guardrails/away) | ユーザーが10分以上操作も発言もしていない間は、確認の画面の代わりに断る（作業者の端末では Mac の操作だけで判定する） |
| 認証情報を渡さない設定（hook ではない） | AI が打つ `aws` と `kubectl` は、認証情報の場所を指定しなければ、認証情報を見つけない（`claude/.claude/settings.json` の `env` が、既定の場所を `/dev/null` に変えている） |

## ハーネス自身を守る

部品の品質がハーネスの品質を決めるので、部品は仕様を先に置いて守る。

![ハーネスのテスト](test-strategy.svg)

テストが自動で流れるのは、gate check、`.dotfiles` の gate merge（中身が check の時と違う時だけ）、`gate before-push` の3つの場面だけ。

- `harness/test/run` が全部品の仕様（部品のフォルダの `*_spec.rb`）を流す。部品の名前を渡せばその部品だけ、`--changed` なら変わった部品だけ流す。gate check と gate merge は `.gate` から `--changed` で呼び、gate before-push は全部品を流す。部品は同時に流し、結果は部品ごとの1行にまとめる（`--verbose` では `rspec` の出力をそのまま流す）
