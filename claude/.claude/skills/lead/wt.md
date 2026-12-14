# lead で wt を使う

SKILL.md の「場所の決まり」を、wt ではこうやる、だけを書く。決まりそのものは SKILL.md にある。使い方は `wt`（引数なし）で出る。

- 分けてある環境を見るのは `wt ls`（流れの1）
- 場所を分けるのは `wt new <branch>`。返ってきた path で作業させる
- 片付けるのは、ユーザーが通したあとに `wt rm <branch>`。`wt` を通さずに worktree を消さない（環境のコンテナとサーバーが残る）
- 強制の削除は `wt rm -f`。自分の判断で使わない
- herdr の中では、`wt new` / `wt rm` が space も開け閉めする。作業者は workers タブに立て、worktree の path で作業させる
