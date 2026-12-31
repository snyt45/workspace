# ハーネス

![ハーネスのアーキテクチャ](architecture.svg)

図の青は私（ユーザー）とその判断、灰は AI、緑は `gate` のコマンド、白は取り込み先、赤は操作を止めるか知らせる守り（実線が hook、破線が設定）。

ハーネスは、AI モデルそのものではなく、その外側で動く枠組み。AI が作るコードや文書（成果物）を、4つの基準（信用できる・価値がある・変更しやすい・理解しやすい）に届かせる。中心は `gate` コマンドで、1つの計画について、開く・確かめる・コミットする・取り込むを、決まった順にだけ進める。

用語は次のとおり。

- lead: ユーザーと話し、作業を分けて渡す AI。ユーザーが話す相手は lead だけ
- worker（図では作業者とも書く）: 渡された計画1つを作る AI
- worktree: 作業ごとに分ける git の作業場所。`wt` で作る
- 必須の指摘と任意の指摘: 計画や差分のレビューで出る指摘。必須の指摘は直さないと通らず、任意の指摘は直さなくても通る

![gate の仕組み](gate.svg)

## 成果物が基準に届くまで

番号は図の番号。7 の後は、リポジトリで道が分かれる。仕事のリポジトリは、main の作業場所の `.gate` に `push` の `before` が無いリポジトリを指す。

1. 依頼する（ユーザー）
2. 計画を開く（lead）: 計画を YAML（title・purpose・spec・scope・design）で書き、`gate plan <計画.yml>` で通し、worktree を作って `gate start <計画.yml>` で開き、worker に渡す。`gate plan` は、AI の計画のレビューに必須の指摘が無ければ通る。`gate start` は、通った時のままの計画だけを開く。計画の書き方は [write-plan](skills/write-plan)
3. 作る（worker）
4. コアのコードを見る（ユーザー）: 仕事のリポジトリだけ。コアのコード（機能の判断が入っている所）ができたら worker が止まり、lead が取り次いで、ユーザーが実物を見て ok する
5. 確かめる（worker）: `gate check`。通ったら lead に報告する。ブランチに main を merge か rebase してコミットが増えた時は、開き直さずに打ち直す（取り込まなくても、dotfiles の道の `gate merge` が rebase する）
6. コミットする（lead）: ユーザーに聞かずに、worktree で `gate ok`。check が通した差分だけがコミットされ、gate が閉じる
7. 実物を見る（ユーザー）: 仕事のリポジトリなら、差分を読み、PR にしてよいかを決める。dotfiles の道は、lead が聞かずに 8 へ進む。名前や見た目の方向、消すと戻せない物、権限・認証・設定の許可、費用が増える事が入る直しだけは、main に入れる前に確認1枚で決める

dotfiles の道（`push` の `before` があるリポジトリ。今は dotfiles と herdr-mods）:

8. main に入れる（lead）: main の作業場所で `gate merge <ブランチ>` を打つと、main に入り、計画の一覧の行に印が付き、worktree が消える
9. push を決める（ユーザー）: 頼まれた作業が終わった所で1日1回、lead が main の作業場所で `gate before-push` と秘密の点検を通し、1日のまとめを兼ねた確認1枚で聞く。手順は [push.md](skills/lead/push.md) にある
10. push する（lead）

仕事のリポジトリの道:

8. push して PR にする（lead）

通らなかった時は次のとおり。

| 番号とコマンド | 通らなかった時 | 誰が何をするか |
|---|---|---|
| 2 `gate plan` | 通らない | lead が出た理由を直して打ち直す |
| 2 `gate start` | 開かない | 通った後に計画を直した時と、通していない時は、lead が `gate plan` を打つ。前の gate が開いたままなら、`gate ok` か `gate abort` で閉じる |
| 4 と 7（実物を見る） | ok が出ない | lead が直す所を worker に伝え、直したら先へ進み直す |
| 5 `gate check` | title・purpose・spec が開いた時から変わった | worker が知らせ、lead が `gate abort` → `gate plan` → `gate start` で開き直す |
| 5 `gate check` | scope の外の変更、検査、レビューで落ちた | worker が直して打ち直す。scope を足すのは lead |
| 5 `gate check` | 足したコメントがある | worker が消す。ユーザーが残してよいと言ったら、lead が `gate check --approve-comments` |
| 5 `gate check` | レビューの不合格が合計3回（ほかの失敗は数えない） | worker は知らせて止まる。lead が計画を見直して開き直すと、0回に戻る |
| 6 `gate ok` | 断られた | worker が check を打ち直す |
| dotfiles の 9 `gate before-push` | 落ちた | lead が原因の直しを作業にして main に入れてから打ち直す |
| dotfiles の 8 `gate merge` | main に入る前に落ちた（main は変わらない） | lead が原因を直して打ち直す。コードを直す時は、worktree で新しい `gate plan` → `gate start` → `gate ok` の後。出力は共通の git フォルダの `gate/merge.log` |
| dotfiles の 8 `gate merge` | 後片付けで落ちた（main には入っている） | lead が原因を直して `wt rm <ブランチ>`。出力は同じ所 |

各コマンドの動きは `gate --help` と [gate](tools/gate) にある。`gate check` が流す検査（`check` の `run` と `when`）と、push の前に `gate before-push` が流すコマンド（`push` の `before`）と、`gate merge` が後片付けに流すコマンド（`merge` の `after`）は、リポジトリ直下の `.gate` に YAML で書く。`*` や `{` で始まる glob は、YAML では引用符で囲む。完了と push の前に手元で流すテストの範囲も `.gate` だけが決める。流していない範囲は実物を見せる画面か報告に書き、CI があれば CI に任せる。どのファイルを変えると何が流れるか、`gate before-push` と `gate merge` が何を流すか、どの行にも当たらないファイルがいくつあるかは、`gate tests` で見える。`gate check` の画面には、流したコマンドごとに当たったファイルと出力の最後の1行が出て、どの行にも当たらないファイルは `no test for` で名前が出る。時間のかかる間は、今の段を `progress` の行に出し、herdr の端末の中では同じ文を端末の `gate` のラベルに書く。`gate check` は、まだ終わっていない物の名前（`テスト・レビュー中`・`テスト中`・`レビュー中`）、`gate plan` は `計画中`・`計画のレビュー中`、`gate merge` は `main へ取り込み中`・`取り込み前のテスト中`、`gate before-push` は `push 前のテスト中`。ラベルは、書いたコマンドが終わると外れる。ひな形を書いた後の `計画中` だけは残り、Claude の返事が終わった時に Stop の hook が `gate end-planning` で外す。gate が開いている間、そのフォルダにいる作業者（`worktree=<リポジトリの一番上の名前>` と `lead=<リードの番号>` のラベルが付いた端末）の `gate` のラベルは `実装中` になる。`gate start` と、通らずに終わった `gate check` が付け、通った `gate check`、`gate ok`、`gate abort` が空にする。`gate check` の間に出る `テスト中`・`レビュー中` は打った端末にだけ付き、作業者のラベルは打った端末のラベルを消した後に書く。`start-worker` も、gate が開いているフォルダに作業者を立てたら、その端末に `実装中` を付ける。端末を調べられない時はラベルを付けずに続ける。`gate start` と `gate ok` は、`lead=<番号>` のラベルがある作業者の端末で打つと断る（サブエージェントはリードと同じ端末の番号を持つので止まらない）。閉じた計画の記録は `gate log` で読める。

gate の外では、guardrails が操作の前後や返事の時に自動で動き、止めるか知らせる（中身は「部品」の表）。

## 受け入れ基準

![受け入れ基準の使われ方と守られ方](criteria-flow.svg)

確認項目の全文は [acceptance-criteria.yml](acceptance-criteria.yml) にある。コードや文章の細かい基準は、design-principles・project-goals・empirical-research・nihongo のスキルが持つ。差分のレビューは、リポジトリの一番上に `.review-criteria.yml` があれば、`replace:` の `from` と `to` の組で確認項目の文を置き換えて AI に渡す（`from` は acceptance-criteria.yml の文と同じ文）。`from` が共通の基準に無い時や形が違う時は、理由を出して失敗する。

## レビュー

![レビューの流れ](review-flow.svg)

必須の指摘が無ければ合格する。指摘を確かめる役が必須か任意かを答えなかった指摘が残った時も、不合格になる。合格した時に任意の指摘が残っていれば、`gate check` が1件1行で出す。計画と差分のレビューは、既定では Claude（Max プラン）の `claude -p` で動き、別のサービスに向ける環境変数は AI に渡さない。環境変数 `REVIEW_AI` にコマンドを入れると、そのコマンドで動く。

受け入れ基準かレビューの指示文を変えると、gate check は、欠陥を入れた見本でレビューを測り、見逃しか誤りが増えていれば落とす。手で測る時は [samples/measure](tools/review/samples/measure) を打つ。

## 部品

- skills: AI が読んで従う手順と基準。リポジトリの `claude/.claude/skills/<名前>` にリンクがあり、Claude に見える
- tools: 人や AI が打つコマンドと、gate が呼ぶ部品。`bin/bin/<名前>` にリンクがある物は、名前で打てる
- guardrails: 操作の前後や返事の時に自動で動く判定（hook）。入口は `guardrails/hook`
- test: ハーネス自身のテストの仕組み（[ハーネス自身を守る](#ハーネス自身を守る)）
- lib（`tools/lib`、`guardrails/lib`）: 部品が共有する Ruby

skills:

- [lead](skills/lead): 作業を分けて worker に渡し、報告をまとめてユーザーに返す。始める時に見る物を出す `lead-start` と、worker を立てる `start-worker` と、worker を閉じる `close-worker` と、lead の引き継ぎ（handoff）も持つ
- [write-plan](skills/write-plan): 計画を書いて止まり、決めることを聞く
- [prototype](skills/prototype): 方向が決まっていない時に、小さな案を並べて比べる
- [write-doc](skills/write-doc): 読み物を workflow で作る
- [teach](skills/teach): 理解して定着するように教える
- [design-principles](skills/design-principles): コード・設定・文書・図・指示文を作る、直す、レビューする時の原則
- [project-goals](skills/project-goals): できた物の目標と、ユーザーに聞くこと
- [empirical-research](skills/empirical-research): 事実の扱いと確かめ方
- [nihongo](skills/nihongo): 日本語の文の書き方（外から取り込んだ物）

tools:

- [gate](tools/gate): 計画1つで開き、確かめて、コミットして取り込む
- [harness-trend](tools/harness-trend): 前と後の期間の数から、ハーネスが良くなっているかを判定して出す
- [review](tools/review): gate が呼ぶ、計画と差分のレビュー。合否の決め方もここにある
- [wt](tools/wt): worktree を作る・消す・並べる。サーバーの起動と停止も持つ
- [peek-agent](tools/peek-agent): 別の space の claude の端末を、このペインに映す
- [agent-files](tools/agent-files): AI が見せたファイルと報告の一覧から選んで開く。ページ（報告・HTML・描いた Markdown）は端末の中の terminal-browser で開く。ファイルの見せ方のスキル（show-file）も持つ
- [talk](tools/talk): 報告の窓が読む置き場に、どの作業の話かを付けて報告と質問を1件書き（案を選ぶ質問は、例・答えごとの結果・推す理由・前の決定・根拠が欠けると断る）、同じ中身を文字（`talk print` で出せる）でも残し、開閉は `<details>` と `</details>` の行で囲む。行の番号のある根拠と、先頭の列の見出しを「場所」にした表は、ページで件数だけの開閉1つにまとめ、開くと前後3行の色付きのコードを出す。`talk show` のページでは、選んだ文にコメントを付けて `<報告の名前>.comments.json` に溜め、右上のボタンから一覧を開き、カードと一覧のボタンは英語（Comment・Save・Edit・Delete）、送った物（返事の `comments` に `id` と `text` が同じ物がある）は消す。選んだ文のそばの「Explain」を押すと、選んだ文と今のページの報告の全文を、道具を渡さない別の Claude に渡して説明をカードに出し、「Ask more」で同じ Claude に続けて聞き、「Comment」で最後の答えを引いたコメントの欄を開く。答えを待つ間にカードを閉じる・報告を替える・窓を閉じると、動いている Claude を止める。`talk --replace` は、同じ作業の新しい報告を書いてから、直前の報告とページと .md を消して置き換える（前の報告に返事かコメントがあれば断る）

guardrails:

| 守り | 何を止めるか・知らせるか |
|---|---|
| [command](guardrails/command) | 本番を指すコマンド、適用や一括更新のコマンド、広すぎる削除を止める。書いたスクリプトのファイルを同じ命令で動かす時は、中身を追わない |
| [commit](guardrails/commit) | gate が開いている時と `.gate` があるリポジトリでは、直接の `git commit` を止める。main への push は確認を出す。仕事のリポジトリでは、gate ok していない中身を送る前に確認を出す |
| [confidential](guardrails/confidential) | 秘密情報か社内の言葉がある commit・push を止める。調べられない git push と gh stack の送る命令も止め、commit は知らせるだけにする |
| [reply](guardrails/reply) | 報告の窓を使う space のリードが talk を打たずに質問で終えると、先に talk で出し、返事に同じ確認1枚の全文を貼るように差し戻す。talk で書いた報告の全文が返事に無いと、欠けている行の例と全文のファイルを出して差し戻す |
| 認証情報を渡さない設定（hook ではない） | AI が打つ `aws` と `kubectl` は、認証情報の場所を指定しなければ、認証情報を見つけない。`claude/.claude/settings.json` の `env` が、既定の場所を `/dev/null` に変えている |

## ハーネス自身を守る

部品の品質がハーネスの品質を決めるので、部品は仕様を先に置いて守る。

![ハーネスのテスト](test-strategy.svg)

テストが自動で流れるのは、gate check、`.dotfiles` の gate merge（中身が check の時と違う時だけ）、`gate before-push` の3つの場面だけ。

- 部品ごとの仕様は、部品のフォルダの `*_spec.rb`（RSpec）。`requirement` に規則の文を、`it` に例を書く。文の形は `harness/test/requirement_sentence.rb` が検査する
- `harness/test/run` が全部品の仕様を流す。部品の名前を渡せばその部品だけ、`--changed` なら変わった部品だけ流す。gate check と gate merge は `.gate` から `--changed` で呼び、gate before-push は全部品を流す。例の多い部品は組に分けて同時に流し、結果は部品ごとの1行にまとめる（`--verbose` では分けない）
