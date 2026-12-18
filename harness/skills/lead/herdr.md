# lead を herdr の中で動かす

SKILL.md の各場面で、herdr ですることを足す。

## リードが始めるとき

- 最初に `hc --skill` を読む。画面を操作する前に `herdr-app --skill` を読む
- 自分（`$HC_TERMINAL_ID`）のいるタブを `herdr-app ls` で見て、`lead` でなければ `tab.rename --id <タブの id> --name lead` にする
- 自分のタブを `tab.move --id <タブの id> --index 1` で、space の一番左に置く
  - なぜ: サイドバーは、一番左のタブの最初の端末の場所で、space の名前と親子を決める。作業者のタブが左に来ると、worktree の space が入れ子にならない
- 使用量は `~/.claude/statusline.rb usage` で見る。作業者の ctx は、作業者のステータス行で見る

## リードは、いつも

- space ごとに1人。作業者は、同じ space の `workers <リポジトリ名>` タブにペインで並べる
- `tab.new` には `--space`、`pane.split` と `pane.close` には `--pane`、`tab.rename` と `tab.move` には `--id` を必ず付ける
- 立てるときは `--focus false` を付ける
- 番号は、コマンドの中にだけ書く。送り主の番号は、`hc ls --json` の `labels.name` で名前に直して読む

## リードが作業者を立てるとき

1. 1体目は、`tab.new` で workers タブを作って立てる。起動するのは `claude --permission-mode auto --model <別名>`
2. 2体目からは、workers タブを `pane.split` で割る。まず右、次に左右をそれぞれ下に割り、2×2 までにする
3. 名前を `~/.claude/skills/lead/scripts/pick_name.rb worker` で引き、`pane.rename` と `hc label <番号> name=<名前>` の両方で付ける
   - 1体に付けてから、次の名前を引く。同じ名前は、全 space で1人だけにする
   - 何も返らなければ、名前を付けずにユーザーに知らせる
4. リード自身の名前は `hc get $HC_TERMINAL_ID` の `labels.name` で見る。無ければ `pick_name.rb lead` で引いて、同じように付ける
5. 「作業者の決まり」の `<連絡先>` は `$HC_TERMINAL_ID` の値にし、最後に次の1行を足す

```
- ユーザーの見ている space も動かさない。連絡は hc send <番号> でする。hc の使い方は hc --skill にある
```
