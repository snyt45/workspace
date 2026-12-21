# ハーネス

![ハーネスのアーキテクチャ](architecture.svg)

AI が作業するための枠組み全体。lead が計画して worker に任せ、成果物を受け入れ基準に当ててから、承認を求める。部品の組み合わせで成り立つ。

## 受け入れ基準

4つの基準（価値がある・変更しやすい・理解しやすい・信用できる）の確認項目と、合格の決め方は、[acceptance-criteria.yml](acceptance-criteria.yml)が正本（YAML）。基準ごとに `name` と、確かめる役 `role`・確認項目 `text` の `items` を持ち、前置き `intro` と合格の決め方 `decision` の文も持つ。読むのは `tools/review/criteria.rb` の1か所で、gate とレビューの AI が使う。

いま動いているのは、合格の決め方の1（自動チェック、gate check）だけ。

## 仕様を先に置く

部品を直す時の一番の課題は、部品を理解して作っても、作業の途中の指摘で雑に直してしまうこと。直すうちに部品の使命がブレ、細かい基準や記述が増え、何が要って何が要らないか分からなくなる。だから、仕様を先に置く。

## 一番のコア: 部品ごとの仕様と run

部品ごとに仕様を持つ。run が全部品の仕様を流し、部品が仕様どおりかを見る。

```
harness/test/run                  全部品の仕様を流す
harness/test/run wt/portless-switch  1つの部品だけ流す（部品の中の道具は 部品/道具）
harness/test/run --changed          環境変数 GATE_FILES（変わったファイル）が入る部品だけ流す。gate check の .gate が使う
```

部品が2つ以上なら同時に走らせ、出力は部品の順に並べて、最後に落ちた部品の名前を出す。

仕様が前提にあるので、部品の中の変更が意味なく行われず、部品の外の物も都度作られる。責務をはっきり決めて、ほかが入り込む隙をなくす。大きく変わるときは、部品を足す。

仕様は spec.md に書く。画面の例に書けない物（信号で落ちた時の後始末、端末の描き直し、色など）だけを `<部品>_spec.rb` に書く。

### spec.md

部品のフォルダの `spec.md` に、規則を見出しの1文で書き、その下に、打つコマンドと画面に出る物の例を置く。例はそのまま実行され、画面が違えば spec.md との差分を `-`（spec.md）と `+`（実際）で出す。

````
## worktree の名前を渡すと、portless-switch は、接続先を指定された worktree のサーバーに変える

```console
$ portless-switch api b
http://api.localhost -> http://b.api.localhost
```
````

- 規則の文は、主語（`<部品> は`）を持ち、指す言葉（その・これなど）を使わず、80字までにする。どの規則にも例を1つ以上付ける。規則と例のほかの文は、「〜場合」で終わる状態の説明だけ
- 始めの状態は、`状態` の枠に書く。最初の枠はどの例にも効く。規則の下の枠は、次の見出しまでの例に効き、最初の枠は引き継がない
- 失敗の例（`(exit 1)`）は、標準出力が空であること（理由は標準エラー出力）まで見る
- 規則の文の書き方が決まりに合わなければ、行番号と理由を出す

hook の例は、`hook` の枠に書く。行は「種類、空白2つ以上、中身」の形。中身の書き方は部品ごとに違うので、spec.md の冒頭で説明する。

````
```hook
止まる  git commit -m x
理由    gate start
通る    git status
```
````

| 種類 | 意味 |
|---|---|
| 止まる | 実行されず、理由が返る |
| 通る | 何も出さずに実行される |
| 知らせて通る | 理由を出して実行される |
| 確認を出す | 実行を保留して、ユーザーに確認が出る |
| 差し戻す | 書き換えや返事が済んだ後に、直すよう返る |
| 理由 | 直前の行で返る文に含まれる言葉 |

2行以上の命令は、2行目からを8文字下げて書く。

### starting_state.rb

部品のフォルダに置く、`SpecMdWorld` を継いだ `StartingState` クラス。`状態` の枠の行を受け取り、一時フォルダに状態と、外の道具の偽物を作る。違いは次のメソッドで決める。`run` の引数の既定値を変えても、例には効かない。

| メソッド | 決めること |
|---|---|
| `judge` | `hook` の枠の1行を hook に渡し、種類と理由を返す（hook の部品では必須） |
| `command_folder` | コマンドを打つフォルダ |
| `command_env` | コマンドに渡す環境変数 |
| `before_command` | コマンドを打つ前の準備 |
| `steady` | 毎回変わる文字（一時フォルダ、コミットの番号など）を、決まった印に置き換える。印は spec.md の冒頭で説明する |
| `failed?` | 失敗と見なす終了コード |

### `<部品>_spec.rb`

requirement に規則を書き、it に検査を書く。

## ハーネス自身のテストと、テストの仕組み

テストの仕組みは `harness/test/` に置く。どの部品にも属さない物だけで、部品の spec が使う準備（`starting_state.rb`、`agent_files_sandbox.rb` など）は部品のフォルダにある。

- `run`: 入口（旧 doctor）。部品を渡せばその部品だけ、`--changed` なら変わった部品だけ流す。`harness/test/` の下が変わると、`--changed` は全部の部品を流す
- `harness_spec.rb`: ハーネス全体の決まり。部品のあとに流す。`run` 自身の動きと、どの tool も `-h`・`--help` で使い方を出し、`bin/bin` のリンク越しでも動くこと
- `sandbox.rb`: 一時フォルダ。HOME と XDG_* を替え、残ったプロセスを止める。dotfiles の `test/` も使う
- `spec_md/`: spec.md を読み、例を打ち、画面を比べる
- `spec_helper.rb`・`Gemfile`・`Gemfile.lock`: RSpec の読み込みと、入れる gem の版

## 部品の地図

図の部分ごとに並べる。1つの部品は1か所だけに載せる。tools と guardrails の仕様は、どれも部品のフォルダの `spec.md`。skills の仕様は、teach の `spec.md` だけ。

フォルダの違い:

- skills: AI が読んで従う手順と基準。`claude/.claude/skills/<名前>` からここへのリンクで Claude に見える
- tools: 人も AI も打つコマンド。`bin/bin/<名前>` からここへのリンクで打てる
- guardrails: 操作の直前や返事の直前に自動で動く判定（hook）

### 進行管理

- [lead](skills/lead): ユーザーはリードとだけやり取りする。同じ部品に、リードの話題を新しいリードに引き継ぐ [handoff](skills/lead/handoff)（会話が20万トークンを超えた時とユーザーが頼んだ時）と、herdr の中で作業者の claude を1体、名前と作業者の決まりを付けて立て、作業の文を渡す [start-worker](skills/lead/start-worker) がある。リードが作業者に渡す物は計画のファイル1つで、承認依頼は `gate log` の記録から作る（gate が計画1つで開く形に変わるまでは、`gate start` の今の引数は下の gate の行が正本）
- [write-plan](skills/write-plan): 大きめの仕事の始まりに、コードを変えずに計画の md を書いて止まり、決めることを聞く。計画があれば次の作業と待っている判断を出す。コミット1つ分の計画の型の説明もここだけにあり、読み方は `tools/lib/plan.rb` の1か所。同じ部品に、判断を選ぶだけの形に下調べする decision.md（旧 decision スキル）と、要件・仕様・受け入れ条件を場面・主語・することの順の文で書く ears.md（旧 ears スキル）がある
- [prototype](skills/prototype): 方向が決まっていない時に、小さな案を作らせて比べ、ユーザーに選んでもらう（旧 variants）
- [peek-agent](tools/peek-agent): 別の space の claude の端末を、このペインに映す（旧 peek）

### 作業環境

- [wt](tools/wt): worktree を作る・消す・並べる。サーバーの起動と停止は各リポジトリの `.wt.sh`（`repos/` に置き、link.rb が $HOME へ張る）。同じ部品に、プロジェクトの裏のプログラムを hc の端末で動かす・待つ・起動し直す・止める [hc-bg](tools/wt/hc-bg) と、http://<名前>.localhost の向き先を、動いている worktree か URL に変える [portless-switch](tools/wt/portless-switch) がある

### レビュー

- [gate](tools/gate): YAML の計画（title・purpose・scope・spec・design。読み方は `tools/lib/plan.rb`）1つで開き、見せた差分と同じ物だけをコミットする（`gate start <計画>`。範囲は計画の scope、コミットメッセージは title と purpose から作る）。ok と、レビューまで進んだ abort は、作業の記録（計画・対象のファイル・検査と秒数・check の画面）を `.git/gate/log.jsonl` に足し、`gate log [<コミット>]` で出す。開くと触る部品の規則を出し、check は仕様の変更を最初に出し、`.gate` の検査が失敗すれば止める。`.gate`（リポジトリの先頭に置く検査の表）は1行に「glob コマンド」で、glob が `**` だけの行はどのファイルにも当たる。検査のコマンドには、対象のファイル（持ち込みを除く）を環境変数 `GATE_FILES` に1行に1つで渡す。`.gate` に `@review コマンド` の行があれば、start は計画を `tools/review/review-plan` に読ませ（必須の指摘があれば開かない）、check は自動チェックの後にそのコマンドを呼び、返った JSON を機械で確かめる（不合格が3回になると check を断る。回数は、同じ title・purpose・spec の記録から数える）
- [review](tools/review): 成果物が基準に合うかを調べる。`review` は、作業フォルダの差分を初見レビューと敵対的レビューに同時に読ませ、合否を自分で決め、終了コード（0 合格・1 不合格・2 実行できない）と、問題を1件1行にした短い文を返す（`--record <ファイル>` で、判定を付けた JSON を記録用に書く。AI を呼ぶコマンドは環境変数 `REVIEW_AI`。既定のコマンドと秒数、呼び方は `tools/lib/ask_ai.rb` に1つだけあり、`samples/measure` も使う。指示文は `prompts/`）。`check-comments` は、足されたコメントを調べる（`.gate` から呼ぶ）。どちらも bin/bin には張らない。同じ部品の `samples/` に、review の当たり具合を測る問題集と採点のコマンドがある。問題集は作り物の見本（変更前・変更・計画・正解の一覧）、採点は `samples/measure` で、見本の全部に review を掛けて当たり・外れ・見逃しを数え、`--expand` で見本の1つを空のフォルダに広げる。作る前の計画を読む `review-plan`（`samples/measure --plans` で計画の見本に掛ける）もある。計画の見本は `samples/plans/<名前>/`（plan.md と answers.tsv だけ。リポジトリと見なすのは `samples/loans-giveback/before`）

### 受け入れ基準

細かい基準の正本。

- [design-principles](skills/design-principles): 設計とコードレビューの基準
- [writing-rules](skills/writing-rules): 文章と情報設計の基準（旧 essence）。成果物に制作の経緯を出さない原則も持つ（旧 sanitize-artifacts）
- [nihongo](skills/nihongo): 日本語の文の書き方（外から取り込んだ物）

### ガードレール

hook はどれも部品の `hook`。

- [comment](guardrails/comment): コードに足されたコメントを差し戻す（外の道具の癖と具体的な例は確かめて残せる）。何がコメントかの判定は `tools/review/added_comments.rb`（review と共有）
- [command](guardrails/command): 本番を指すコマンドと、反映・一括更新のコマンドを止める
- [commit](guardrails/commit): gate が開いている間と、`.gate` があるリポジトリでの git commit を止める（コミットは gate ok だけがする）。Edit・Write・NotebookEdit が `.gate` のあるリポジトリの `.git` の中を書き換えるのも止める。origin の既定ブランチ（main）へ送る git push には、止めずに、送るブランチとコミット数を添えた確認を出す（`.gate` の有無に関わらない）
- [confidential](guardrails/confidential): 秘密情報と社外秘が入った commit・push を止める。判定は `scan`
- [reply](guardrails/reply): 「確かめた」と言う行に、会話の記録と合う根拠を付けさせる（Stop hook）。同じ hook が、返事が nihongo の決まりから外れていないかも見て、外れたら差し戻す

### そのほか

- [write-doc](skills/write-doc): 読み物を、本文を書かずに workflow で作る（旧 doc）。workflow の write-doc と pr は `workflows/` に置き、`claude/.claude/workflows/` からここへリンクする
- [code-evidence](skills/code-evidence): コードの今の挙動を、根拠と別の AI の確認を付けて残す
- [teach](skills/teach): 理解して定着するように教える。quiz の形を出す前に調べる hook は `scripts/quiz_form.rb`、採点する hook は `scripts/quiz_grade.rb`
- [agent-files](tools/agent-files): AI が見せたファイルの一覧から選んで開く（旧 reads。履歴は `~/.local/state/reads.tsv`）。返事の中の、絶対パスだけの行は、Stop hook（`hook`）が履歴に足す。同じ部品のスキル show-file（`show-file/`）は、ユーザーに見せるファイルの書き方と示し方

## 進め方

ユーザーのチェックが通った部品から、harness/ に移す。最後は全部を移す。
