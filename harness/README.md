# ハーネス

![ハーネスのアーキテクチャ](architecture.svg)

AI モデルそのものではなく、その外側で動く枠組み。AI が作るコードや文書（成果物）を、4つの基準（信用できる・価値がある・変更しやすい・理解しやすい）に届かせる。中心は `gate` コマンドで、1つの計画について、開く・確かめる・コミットする・取り込むを、決まった順にだけ進める。

用語は次のとおり。

- lead: ユーザーと話し、作業を分けて渡す AI。ユーザーが話す相手は lead だけ
- worker（図では作業者とも書く）: 渡された計画1つを作る AI
- worktree: 作業ごとに分ける git の作業場所。`wt` で作る
- 必須の指摘と任意の指摘: 計画や差分のレビューで出る指摘。必須の指摘は直さないと通らず、任意の指摘は直さなくても通る

![gate の仕組み](gate.svg)

## 成果物が基準に届くまで

1. 計画を開く（lead）: 計画を YAML（title・purpose・spec・scope・design）で書き、worktree を作って、そこで `gate start <計画.yml>` を打つ。`gate start` は計画を AI にレビューさせ、必須の指摘があれば開かない。開いたら worker に渡す。計画の書き方は [write-plan](skills/write-plan) にある
2. 作る（worker）: 計画に沿って作る
3. 確かめる（worker）: `gate check`。落ちたら直して打ち直し、通ったら lead に報告する
   - title・purpose・spec を開いた時から変えると落ちる。直す時は lead が `gate abort` してから `gate start` で開き直す
   - 差分のレビューの不合格が合計3回になると、次の check は断られる。worker は lead に知らせて止まり、lead が計画を見直して開き直す（`gate abort` → `gate start`）。開き直すと0から数え直しになる
   - 足したコメントがあると落ちる。ユーザーが残してよいと言ったコメントは、lead が `gate check --approve-comments` で通す
   - worker のブランチに main を merge か rebase してコミットが増えた時は、開き直さずに check を打ち直す
4. コミットする（lead）: 差分をユーザーに見せ、承認をもらってから、その worktree で `gate ok` を打つ。check が通した差分だけがコミットされ、gate が閉じる
   - 承認されなければ、lead が直す所を worker に伝える。gate は開いたままで、worker が直して check から繰り返す
   - `gate ok` が断られたら、worker が check を打ち直す。差分が変わった時は、承認からやり直す
5. main に入れる（lead）: リポジトリで分かれる
   - main の作業場所の `.gate` に `@merge` の行があるリポジトリ（今は dotfiles）: main の作業場所で `gate merge <ブランチ>` を打つ。成功すると、後片付けで worktree が消える
     - main に入る前に落ちた: その worktree で直す計画を `gate start` し、`gate ok` まで進めてから、`gate merge` を打ち直す
     - main に入った後の後片付けで落ちた: worktree が残るので、原因を直して `wt rm <ブランチ>` で消す
     - どちらも、出力は共通の git フォルダ（`git rev-parse --git-common-dir`）の `gate/merge.log` に残る
   - 行が無い: ユーザーに push の承認をもらい、push して PR にする

各コマンドの動きは `gate --help` と [gate](tools/gate) にある。`gate check` が流す検査（`glob コマンド` の行）と、`gate merge` が流すコマンド（`@merge`・`@cleanup` の行）は、リポジトリ直下の `.gate` に書く。閉じた計画の記録は `gate log` で読める。

gate の外では、guardrails が操作の前後や返事の時に自動で動き、止めるか知らせる（中身は「部品」の一覧）。

## 受け入れ基準

4つの基準を確認項目に分けた物が受け入れ基準で、差分のレビューはこれに照らして指摘を出す。確認項目は [acceptance-criteria.yml](acceptance-criteria.yml) にある。コードや文章の細かい基準は、design-principles・writing-rules・nihongo のスキルが持つ。

## レビュー

![レビューの流れ](review-flow.svg)

必須の指摘が無ければ合格する。指摘を確かめる役が必須か任意かを答えなかった指摘が残った時も、不合格になる。計画と差分のレビューは、既定では Claude（Max プラン）の `claude -p` で動き、別のサービスに向ける環境変数は AI に渡さない。環境変数 `REVIEW_AI` にコマンドを入れると、そのコマンドで動く。

## 部品

- skills: AI が読んで従う手順と基準。リポジトリの `claude/.claude/skills/<名前>` にリンクがあり、Claude に見える
- tools: 人や AI が打つコマンドと、gate が呼ぶ部品。`bin/bin/<名前>` にリンクがある物は、名前で打てる
- guardrails: 操作の前後や返事の時に自動で動く判定（hook）。入口は `guardrails/hook`
- test: ハーネス自身のテストの仕組み（[ハーネス自身を守る](#ハーネス自身を守る)）
- lib（`tools/lib`、`guardrails/lib`）: 部品が共有する Ruby

skills:

- [lead](skills/lead): 作業を分けて worker に渡し、報告をまとめてユーザーに返す。worker を立てる `start-worker` と、lead の引き継ぎ（handoff）も持つ
- [write-plan](skills/write-plan): 計画を書いて止まり、決めることを聞く
- [prototype](skills/prototype): 方向が決まっていない時に、小さな案を並べて比べる
- [write-doc](skills/write-doc): 読み物を workflow で作る
- [teach](skills/teach): 理解して定着するように教える
- [design-principles](skills/design-principles): 設計とコードレビューの基準
- [writing-rules](skills/writing-rules): 文章と情報設計の基準
- [nihongo](skills/nihongo): 日本語の文の書き方（外から取り込んだ物）

tools:

- [gate](tools/gate): 計画1つで開き、確かめて、承認して取り込む
- [review](tools/review): gate が呼ぶ、計画と差分のレビュー。合否の決め方もここにある。打つコマンドは無い
- [wt](tools/wt): worktree を作る・消す・並べる。サーバーの起動と停止も持つ
- [progress](tools/progress): リポジトリの計画の一覧と gate の記録を JSON で出す
- [peek-agent](tools/peek-agent): 別の space の claude の端末を、このペインに映す
- [agent-files](tools/agent-files): AI が見せたファイルの一覧から選んで開く。ファイルの見せ方のスキル（show-file）も持つ
- [terminal-output](tools/terminal-output): 足した行のうち、端末に日本語を出す行を見つける

guardrails:

- [command](guardrails/command): 本番を指すコマンド、適用や一括更新のコマンド、広すぎる削除を止める
- [commit](guardrails/commit): gate が開いている時と `.gate` があるリポジトリでは、直接の `git commit` を止める。main への push は確認を出す
- [confidential](guardrails/confidential): 秘密情報か社内の言葉がある commit・push を止める
- [comment](guardrails/comment): 編集で足されたコメントを知らせる（止めない）
- [reply](guardrails/reply): 根拠の無い「確かめた」と、書き方の決まりから外れた返事を差し戻す
- [read-before-write](guardrails/read-before-write): 品質のスキルを読む前の書き込みを止める

## ハーネス自身を守る

部品の品質がハーネスの品質を決めるので、部品は仕様を先に置いて守る。

![ハーネスのテスト](test-strategy.svg)

テストが自動で流れるのは、gate check と、`.dotfiles` の gate merge の2つの場面だけ。

- 部品ごとの仕様は、部品のフォルダの `*_spec.rb`（RSpec）。`requirement` に規則の文を、`it` に例を書く。文の形は `harness/test/requirement_sentence.rb` が検査する
- `harness/test/run` が全部品の仕様を流す。部品の名前を渡せばその部品だけ、`--changed` なら変わった部品だけ流す。gate check は `.gate` から `--changed` で呼び、gate merge は全部品を流す
