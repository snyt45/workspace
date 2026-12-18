# ハーネス

AI が作業するための枠組み全体。部品の組み合わせで成り立つ。

## 目的

信用できる・理解しやすい・変更しやすい・価値のないものを入れない。

一番の課題は、部品を理解して作っても、作業の途中の指摘で雑に直してしまうこと。直すうちに部品の使命がブレ、細かい基準や記述が増え、何が要って何が要らないか分からなくなる。だから、仕様を先に置く。

## 一番のコア: 部品ごとの仕様と doctor

部品ごとに、仕様の表（`<部品>_spec.rb` の requirement）を持つ。doctor が全部品の仕様を流し、部品が仕様どおりかを見る。

```
harness/doctor          全部品の仕様を流す
harness/doctor gate     1つの部品だけ流す
```

仕様が前提にあるので、部品の中の変更が意味なく行われず、部品の外の物も都度作られる。責務をはっきり決めて、ほかが入り込む隙をなくす。大きく変わるときは、部品を足す。

## 部品の地図

### skills

- lead（移す予定）: ユーザーはリードとだけやり取りする
- variants（移す予定）: 案を作らせて比べ、いいとこ取りを繰り返す。名前は変えたい

### tools

- [gate](tools/gate): いま入っている。仕様は `tools/gate/gate_spec.rb`
- [wt](tools/wt): worktree を作る・消す・並べる。サーバーの起動と停止は各リポジトリの `.wt.sh`（`wt/` に置き、link.rb が $HOME へ張る）。仕様は `tools/wt/wt_spec.rb`。`bin/bin/wt` はここへのリンク
- [hc-bg](tools/hc-bg): プロジェクトの裏のプログラムを hc の端末で動かす・待つ・起動し直す・止める。仕様は `tools/hc-bg/hc-bg_spec.rb`。`bin/bin/hc-bg` はここへのリンク
- [portless-switch](tools/portless-switch): http://<名前>.localhost の向き先を、動いている worktree か URL に変える。仕様は `tools/portless-switch/portless-switch_spec.rb`。`bin/bin/portless-switch` はここへのリンク
- [peek-agent](tools/peek-agent): 別の space の claude の端末を、このペインに映す（旧 peek）。仕様は `tools/peek-agent/peek-agent_spec.rb`。`bin/bin/peek-agent` はここへのリンク
- [agent-files](tools/agent-files): AI が見せたファイルの一覧から選んで開く（旧 reads。履歴は `~/.local/state/reads.tsv`）。仕様は `tools/agent-files/agent-files_spec.rb`。`bin/bin/agent-files` はここへのリンク

### guardrails

- [comment](guardrails/comment): コードに足されたコメントを差し戻す（外の道具の癖と具体的な例は確かめて残せる）。仕様は `guardrails/comment/comment_spec.rb`。hook は `hook`
- [command](guardrails/command): 本番を指すコマンドと、反映・一括更新のコマンドを止める。仕様は `guardrails/command/command_spec.rb`。hook は `hook`
- [commit](guardrails/commit): gate が開いている間の git commit を止める（コミットは gate ok だけがする）。仕様は `guardrails/commit/commit_spec.rb`。hook は `hook`
- [reply](guardrails/reply): 「確かめた」と言う行に、会話の記録と合う根拠を付けさせる（Stop hook）。仕様は `guardrails/reply/reply_spec.rb`。hook は `hook`
- [confidential](guardrails/confidential): 秘密情報と社外秘が入った commit・push を止める。仕様は `guardrails/confidential/confidential_spec.rb`。判定は `scan`、Claude の hook は `hook`

## 進め方

ユーザーのチェックが通った部品から、harness/ に移す。最後は全部を移す。
