# ハーネス

![ハーネスのアーキテクチャ](architecture.svg)

AI が作業するための枠組み全体。lead が計画して worker に任せ、成果物を受け入れ基準に当ててから、承認を求める。部品の組み合わせで成り立つ。

## 受け入れ基準

| 受け入れ基準 | 確認項目 | 確認する役 |
|---|---|---|
| 価値がある | 計画の目的と完了条件を満たし、無いと困る物だけを入れている（家賃を払う価値がある） | 受け入れ判定 |
| 変更しやすい | 責務が分かれ、依存の向きが正しく、同じ知識が2か所に無い。参照先の無い物や、消した道具の記述が残っていない | 自動チェック、敵対的レビュー |
| 理解しやすい | 初めて読む人が、意図と構造を説明できる。コメントは「なぜ」を書いている | 初見レビュー |
| 信用できる | テストが成功し、壊すと止まり、道具の失敗を ok にしない。報告に根拠があり、重大な欠陥が無い | 自動チェック、敵対的レビュー |

この表が正本。コードや文章ごとの細かい項目は、スキルの [design-principles](skills/design-principles)（設計・コード）、[writing-rules](skills/writing-rules)（文章・図）、[nihongo](skills/nihongo)（日本語）が持つ。リポジトリ固有の規約は、そのリポジトリの文書を判定に加える。

worker は作業前に読む。読み飛ばしても、判定が同じ項目を当てるので合格しない。

### 合格の決め方

判定するのは、成果物を作っていない AI。順番は次のとおり。

1. 自動チェック: テスト、静的解析、変更範囲、秘密情報。1つでも失敗なら差し戻す
2. 2つのレビューを同時に行う。どちらも会話の経緯を渡さず、毎回新しい AI に任せる
   - 初見レビュー: 計画と成果物だけを読み、意図と構造を説明する。説明できない所、計画とずれた所を指摘する
   - 敵対的レビュー: 欠陥がある前提で、壊れる入力、抜け道、責務の混在、依存の逆流、重複を探す
3. 受け入れ判定: 確認項目を1つずつ、合格か不合格かと、その根拠（ファイルと行、または実行結果）で埋める。レビューの指摘は、妥当か、直しが必須かを決める

合格は、次の3つがそろった時だけ。

- すべての確認項目が、根拠付きで合格になっている
- 必須と判定された指摘が残っていない
- 判定の後に、成果物と計画が変わっていない

必須にするのは、確認項目に反する指摘。任意にできるのは、どの確認項目にも当たらない好みや改善だけで、判定 AI は当たらない理由を書く。根拠の無い指摘と、根拠の無い合格は、どちらも無効にする。3回差し戻しても合格しなければ lead に戻し、設計方針から見直す。

いま動いているのは、1の自動チェック（gate check）だけ。

### 仕様を先に置く

部品を直す時の一番の課題は、部品を理解して作っても、作業の途中の指摘で雑に直してしまうこと。直すうちに部品の使命がブレ、細かい基準や記述が増え、何が要って何が要らないか分からなくなる。だから、仕様を先に置く。

## 一番のコア: 部品ごとの仕様と doctor

部品ごとに仕様を持つ。doctor が全部品の仕様を流し、部品が仕様どおりかを見る。

```
harness/doctor                  全部品の仕様を流す
harness/doctor portless-switch  1つの部品だけ流す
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

## ハーネス自身のテスト

harness 直下の `*_spec.rb`。部品でなく、ハーネスのリポジトリの自動チェックで、doctor が部品のあとに流す。

- `doctor_spec.rb`: doctor 自身の動き
- `all_tools_spec.rb`: どの tool も `-h`・`--help` で使い方を出し、`bin/bin` のリンク越しでも動く

## 部品の地図

図の部分ごとに並べる。1つの部品は1か所だけに載せる。tools と guardrails の仕様は、どれも部品のフォルダの `spec.md`。skills の仕様はまだ無い。

フォルダの違い:

- skills: AI が読んで従う手順と基準。`claude/.claude/skills/<名前>` からここへのリンクで Claude に見える
- tools: 人も AI も打つコマンド。`bin/bin/<名前>` からここへのリンクで打てる
- guardrails: 操作の直前や返事の直前に自動で動く判定（hook）

### 進行管理

- [lead](skills/lead): ユーザーはリードとだけやり取りする
- [handoff](skills/handoff): リードの話題を、新しいリードに引き継ぐ
- [write-plan](skills/write-plan): 大きめの仕事の始まりに、コードを変えずに計画の md を書いて止まり、決めることを聞く。計画があれば次の作業と待っている判断を出す
- [decision](skills/decision): ユーザーが決める判断を、実在の例・推し・根拠まで下調べして、選ぶだけで済む形にする
- [prototype](skills/prototype): 方向が決まっていない時に、小さな案を作らせて比べ、ユーザーに選んでもらう（旧 variants）
- [ears](skills/ears): 要件・仕様・受け入れ条件・作業の決まりを、場面・主語・することの順の文で書き、抜けを問いにする
- [start-worker](tools/start-worker): herdr の中で、作業者の claude を1体、名前と作業者の決まりを付けて立て、作業の文を渡す
- [peek-agent](tools/peek-agent): 別の space の claude の端末を、このペインに映す（旧 peek）

### 作業環境

- [wt](tools/wt): worktree を作る・消す・並べる。サーバーの起動と停止は各リポジトリの `.wt.sh`（`wt/` に置き、link.rb が $HOME へ張る）
- [hc-bg](tools/hc-bg): プロジェクトの裏のプログラムを hc の端末で動かす・待つ・起動し直す・止める
- [portless-switch](tools/portless-switch): http://<名前>.localhost の向き先を、動いている worktree か URL に変える

### レビュー

- [gate](tools/gate): 触る範囲を決めて開き、見せた差分と同じ物だけをコミットする。開くと触る部品の規則を出し、check は仕様の変更を最初に出し、足されたコメントがあれば止める

### 受け入れ基準

細かい基準の正本。

- [design-principles](skills/design-principles): 設計とコードレビューの基準
- [writing-rules](skills/writing-rules): 文章と情報設計の基準（旧 essence）
- [nihongo](skills/nihongo): 日本語の文の書き方（外から取り込んだ物）

### ガードレール

hook はどれも部品の `hook`。

- [comment](guardrails/comment): コードに足されたコメントを差し戻す（外の道具の癖と具体的な例は確かめて残せる）。何がコメントかの判定は `lib/added_comments.rb` で、gate check も使う
- [command](guardrails/command): 本番を指すコマンドと、反映・一括更新のコマンドを止める
- [commit](guardrails/commit): gate が開いている間と、`.gate` があるリポジトリでの git commit を止める（コミットは gate ok だけがする）
- [edit](guardrails/edit): `.gate` があるリポジトリで、gate を開かないままの編集と、範囲の外の編集を止める
- [confidential](guardrails/confidential): 秘密情報と社外秘が入った commit・push を止める。判定は `scan`
- [reply](guardrails/reply): 「確かめた」と言う行に、会話の記録と合う根拠を付けさせる（Stop hook）
- [nihongo](guardrails/nihongo): 返事が nihongo の決まりから外れたら差し戻す
- [quiz](guardrails/quiz): quiz（`metadata.source` が `quiz:` の問い）の形が teach の決まりと違えば、出す前に止める

### そのほか

- [write-doc](skills/write-doc): 読み物を、本文を書かずに workflow で作る（旧 doc）。workflow の write-doc と pr は `workflows/` に置き、`claude/.claude/workflows/` からここへリンクする
- [code-evidence](skills/code-evidence): コードの今の挙動を、根拠と別の AI の確認を付けて残す
- [show-file](skills/show-file): ユーザーに見せるファイルの書き方と示し方
- [sanitize-artifacts](skills/sanitize-artifacts): 成果物から、指示や制作の途中の話を取り除く
- [teach](skills/teach): 理解して定着するように教える。quiz を採点する hook は `scripts/quiz_grade.rb`
- [agent-files](tools/agent-files): AI が見せたファイルの一覧から選んで開く（旧 reads。履歴は `~/.local/state/reads.tsv`）。返事の中の、絶対パスだけの行は、Stop hook（`hook`）が履歴に足す

## 進め方

ユーザーのチェックが通った部品から、harness/ に移す。最後は全部を移す。
