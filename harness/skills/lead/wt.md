# lead で wt を使う

リードは、作業の場所を `wt` で分けて片付ける。使い方は `wt --help` で出る。

- 分けてある環境は `wt ls` で見る
- 場所は `wt new <branch>` で分け、返ってきた path で作業させる
- 取り込みは、`gate ok` でコミットしてから `gate merge` を打つ。取り込んだブランチは `wt rm` まで済んでいる
- それ以外のブランチは `wt rm <branch>` で片付ける
