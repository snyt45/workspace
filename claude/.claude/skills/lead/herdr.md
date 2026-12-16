# lead を herdr の中で動かす

SKILL.md の各項目を、herdr ではこうやる、だけを書く。決まりそのものは SKILL.md にある。

## 道具の正本

最初に `hc --skill` を読む（送る・読む・待つ・報告の受け方）。画面の操作は `herdr-app --skill`。引数は判断に要る物だけ書き、ほかは各 `--skill` に任せる。

- 作業者 = 端末1つ。連絡先は端末の番号（自分は `$HC_TERMINAL_ID`）。送るのは `hc send <番号> "<文>"`、画面を読むのは `hc read <番号>`
- 報告は `<hc from="…">` の形で、次の入力として届く。送り主の番号は `hc ls --json` の `labels.name` で名前に直して読む。番号を書くのはコマンドの中と、この印だけ
- 名前から番号を引くのは `hc ls --json --label name=<名前>`

## 形とタブ名

- リードは space ごとに1人。作業者は同じ space の `workers <リポジトリ名>` タブに、ペインで並ぶ。ユーザーはこのタブを見れば、誰がいて、誰が動いているかが分かる
- 使い回しの ctx は、作業者のステータス行で見る
- 作業者の端末はリードの子ではない。リードの claude を終えても残る
- リードのタブは `lead`、作業者のタブは `workers <リポジトリ名>`。herdr-app の Agents の欄（mod の agent-cards）は、この名前で役を見分けて顔を描き分ける。正本はここで、agent-cards は読む側。名前を変えるなら、herdr-mods のリポジトリの `mods/agent-cards/model.js` の `ROLES` と `describe()` も一緒に直す

## 流れの1（いまの状態を見る）

- `herdr-app ls` で、自分（`$HC_TERMINAL_ID`）のいるタブが `lead` でなければ、そのタブの id を指して `tab.rename --id <id> --name lead` にする（id を省くと、ユーザーの見ているタブが変わる）。同じ ls で workers タブと作業者を見る
- 使用量は `~/.claude/statusline.rb usage`。自分の画面のステータス行から `5h 47% 7d 56%` の形で返す。読めないときは理由を言って止まるので、そのままユーザーに伝える。モデルごとの枠（Fable の使用量）は出ない

## 場所

- helm で見る作業は、ブランチごとに場所を分ける（SKILL.md の「場所の決まり」の手段で）。分けてから、その中で `~/.config/herdr-app/mods/helm/helm-stack new --agent <作業者の番号>` で helm を作るか、画面の Menu → Create helm で作る

## 作業者の立て方

1. `tab.new --space <自分の space の id>` で、自分の space に `workers <リポジトリ名>` タブを作る（`--space` は必ず付ける。省くと、ユーザーの見ている別の space にタブができる。id は `herdr-app ls` で `$HC_TERMINAL_ID` のいる space）。フォルダはそのリポジトリ、起動するのは `claude --permission-mode auto --model <別名>`、`--focus false`
2. 2体目からは `pane.split` で割る（右、次に左右それぞれを下、の順で 2×2 まで）。`--pane` は必ず指定する。足すときも同じ手順で、いまのタブを割る
3. 入力待ちは `hc read` で確かめる
4. 名前は `~/.claude/skills/lead/scripts/pick_name.rb worker` で引く（どの space でも使っていない名前からランダム）。その名前を、`pane.rename` と `hc label <番号> name=<名前>` の両方に付ける（前者は Agents 欄の絵と名前、後者は呼び出し用）。何体も立てるときは、1体に付けてから次を引く（付ける前は同じ名前が返ることがある）。経験値は名前ごとに貯まるので、名前は全 space で1人だけにする。何も返らなければ空きが無いので、重ねて付けずにユーザーに知らせる
5. リードの名前は `hc get $HC_TERMINAL_ID` の `labels.name` で見る。無ければ `pick_name.rb lead` で引いて、同じように付ける

## 作業者の決まり

`<連絡先>` は `$HC_TERMINAL_ID`。送る文の「リードに連絡する」「相手と直接調整」は `hc send` で行う。決まりの最後に次の1行を足す。

```
- ユーザーの見ている space も動かさないでください。連絡は hc send <番号> で。hc の使い方は hc --skill にあります
```

## 報告の形

返事にファイルを示す前に、1つずつ `reads add --from <自分の名前> <パス> "<題>"` を打つ。`/private/tmp` の下の物は `--keep` を付ける（再起動で消えるため。写しは後の書き換えを映さない）。ユーザーは `reads` で、リードを閉じた後の分まで選んでプレビューで読める

## 閉じるとき

未報告の作業が無いかは `hc read` で見る。閉じるのは自分が立てたペイン・タブ・space だけ。

## リードを区切る

`/clear` は使わない。端末が同じままで、agent-cards のレベルも残るため（レベルは端末1つごとに貯まり、126点たまるたびに転生して Lv.1 に戻り★が1つ付く。閉じると★が名前の記録に移る）。

- 2: 新しいリードは自分の space に `tab.new --space <自分の space の id>` で立てる（`--space` を省くと、ユーザーの見ている別の space にタブができる）。`--focus false`、最初の指示は `--task` で渡す。名前は `pick_name.rb lead` が返すものを、返り値の `terminal` のペインに `pane.rename` と `hc label <番号> name=<名前>` で付ける。何も返らなければ、付けずにユーザーに知らせる
- 3: 新しいリードが止まっているかは `hc read` で見る
- 5: 自分を閉じるのは、最後のコマンドとして `tab.close --id <自分のタブの id>`（id は `herdr-app ls` で `$HC_TERMINAL_ID` のいるタブ）
- 新しいリードは、流れの1でタブを `lead` にする

## 別のリードを立てる

- 2: `herdr-app do space.new` で、その話題のフォルダに space を作り、`claude --permission-mode auto --model opus` を起動する。`--task` で最初の指示を渡し、`--focus false`。タブ名は、新しいリードが流れの1で `lead` にする
- 3: 返り値の `terminal` が新しいリードの番号。作業者のタブは別の space へ移せないので、元の space の workers タブに残る。hc は space をまたいで届く
- 4: 居場所は新しい space の名前で伝える
- 作業者の報告が届いたら、新しいリードへ `hc send` で回す
