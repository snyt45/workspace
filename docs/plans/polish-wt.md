# wt を磨く（記録）

## 診断

いま頭に置く物（`bin/bin/wt` は sh 252 行、関数 30 個）

- 状態がグローバル変数（`worktree_path`・`worktree_branch`・`main_checkout`・`log`・`progress_pid`）で、どの関数がどれを読むか名前から当たらない
- 文字列処理が上に漏れている: worktree の一覧（awk）、wt-info から JSON（jq の `capture`）、フォルダ名（sed）、URL 向けの名前（tr）
- `run_recipe` は `set -e` の癖を避けるための sh の入れ子
- `.wt.sh` に計算がある: toypo-api の空きポート探し（while と算術、`wt ls | jq`）、LMA の `cd apps/core-spa … cd ../..`
- `wt.zsh` の `wt rm` は「中にいたら main へ cd して、失敗したら戻る」を手で書いている
- `.wt.sh` の約束（関数名・どこで動くか・ログ・`wt-info:`）が使い方に無い
- 出す URL が開いて使えない（toypo4store-web は作業名つきの URL だとログインできない）

目標の物（Ruby、上から 使い方 → コマンド → 物 → 配管）

| 物 | 知っていること | 知らないこと |
|---|---|---|
| `Repository` | main のフォルダ、worktree の一覧、ブランチの有無、新しい worktree の置き場所 | `.wt.sh` の中身、表示 |
| `Worktree` | フォルダ・ブランチ、wt-info とログの場所、未コミットの変更 | ほかの worktree |
| `Recipe` | `.wt.sh` の関数を worktree の中で動かし、出力をログへ | 関数の中身 |
| `ProgressLine` | 端末なら、ログの最後の行を毎秒描く | ログの意味 |

入口: `new`・`rm`・`ls`・`path`、`.wt.sh` から `copy-from-main`・`main`・`name`・`free-port`

小さな段

1. `.wt.sh` を直す（URL、hc-bg の新しい入口、ポートの計算を `wt free-port` へ、LMA の cd）
2. `bin/bin/wt` を Ruby に書き直す（Python のテストを通したまま）
3. テストを minitest に移す（`scripts/test/wt_test.rb`、配管は `scripts/test/support/wt_*.rb`）
4. `wt.zsh` の `rm` を短くする
5. `docs/wt.md`、cheatsheet の行

## やったこと

## 確かめたこと

## 決めたこと

## 残したこと
