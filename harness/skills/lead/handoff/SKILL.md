---
name: handoff
description: 同じリポジトリのリードを、新しいリードに替えて引き継ぐ。
---

# handoff

## リードが引き継ぎ文を書くとき

- session-chronicler の「状態を書く」を呼ぶ。渡す中身は、その入口に書かれた物
- 引き継ぎ文に書くのは、次の6つだけ。無い物は書かない
  - 計画の一覧の読む節の名前
  - 次の作業のファイル
  - タスクファイルの場所
  - 受けていて、まだ終わっていない依頼
  - 計画の一覧と git に無い注意
  - 返事待ちの質問がある報告の `.md` の絶対パス。新しいリードは、その報告を最初の返事に全文で出す
- 済んだ作業、コミットの中身、決めたことは書かない。新しいリードは、計画の一覧と git で分かる
- 次の引き継ぎでも要る注意に気づいたら、引き継ぎ文に書かず、リードの決まりかコマンドの `--help` を直す行を計画の一覧に足す

## リードが引き継ぐとき

- `handoff-lead < 引き継ぎ文のファイル` を打つ（5分待つので、Bash の timeout を 360000 以上に延ばす。`handoff-lead --help` に全部ある。cxgo で立てる時は `--cxgo`）

## 全リードを一度に cxgo に替えるとき

- 各 space の `lead` タブにある claude-code の端末は、次で見つける
  - `herdr-app ls | jq -r '.spaces[].tabs[] | select(.name=="lead") | .terminals[] | select(.app=="claude-code") | .terminal'`
- 自分以外の各リードに `hc send <端末> "ユーザーの指示で一括で cxgo に切り替える。handoff スキルの「リードが引き継ぐとき」に従い、引き継ぎ文を標準入力で渡して handoff-lead --cxgo を打って、自分を閉じて"` と送る
- 自分がまだ claude なら、自分も `handoff-lead --cxgo < 引き継ぎ文のファイル` で cxgo のリードに替わる
- 作業者は、新しいリードが `start-worker` で立て直す
