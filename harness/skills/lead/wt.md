# lead で wt を使う

リードは、作業の場所を `wt` で分けて片付ける。使い方は `wt --help` で出る。

- 分けてある環境は `wt ls` で見る
- 場所は `wt new <branch>` で分け、返ってきた path で作業させる。herdr の中でも、作業者は workers タブに立てる
- `gate merge` で取り込んだ枝は `wt rm` まで済んでいる
- それ以外の枝は main に取り込んだ後（PR なら、マージか閉じた後）に、`wt rm <branch>` で片付ける。`wt` を通さずに worktree を消さない
- `wt rm -f` は、自分の判断で使わない
