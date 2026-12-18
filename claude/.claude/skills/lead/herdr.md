# lead を herdr の中で動かす

SKILL.md の各場面で、herdr ですることを足す。

## リードが始めるとき

- 最初に `hc --skill` を読む。画面を操作する前に `herdr-app --skill` を読む
- 自分（`$HC_TERMINAL_ID`）のいるタブを `herdr-app ls` で見て、`lead` でなければ `tab.rename --id <タブの id> --name lead` にする
- 使用量は `~/.claude/statusline.rb usage` で見る。作業者の ctx は、作業者のステータス行で見る

## リードは、いつも

- space ごとに1人。作業者は、同じ space の `workers <リポジトリ名>` タブにペインで並べる
- `tab.new` には `--space`、`pane.split` と `pane.close` には `--pane`、`tab.rename` には `--id` を必ず付ける
- 立てるときは `--focus false` を付ける
- 番号は、コマンドの中にだけ書く。送り主の番号は、`hc ls --json` の `labels.name` で名前に直して読む
- タブの名前の決まりを変えたら、herdr-mods の `mods/agent-cards/model.js` の `ROLES` と `describe()` も直す

## リードが作業の場所を決めるとき

- helm で見る作業は、ブランチごとに場所を分ける。分けた中で `~/.config/herdr-app/mods/helm/helm-stack new --agent <作業者の番号>` を打つか、画面の Menu → Create helm で作る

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

## リードが新しいリードに引き継ぐとき

- 最初の指示は `--task` で渡す
- 名前は `pick_name.rb lead` で引き、作業者と同じように付ける。番号は、返り値の `terminal`
- リードが替わるだけなら、自分の space に `tab.new` で立てる。`/clear` は使わない。自分を閉じるのは、最後のコマンドの `pane.close --pane <自分のペインの id>`。タブは閉じない（ユーザーの nvim のペインが同居していることがある）
- 別のリードなら、話題のフォルダに `space.new` で space を作って立てる。作業者は元の space に残す。居場所は、新しい space の名前で伝える
