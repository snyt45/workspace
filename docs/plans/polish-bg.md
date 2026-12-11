# bg を磨く（hc-bg・portless-switch）

## 診断

### いま頭に置く物と絡まり

- `hc-bg`（sh、110行）: 入口4つ。名前の作り方（フォルダ名を小文字・記号を `-`・32文字に切る）、札（`hc-bg=<git のトップ>`）、jq で hc の JSON を読む式が3か所、`restart` は jq の `@sh` を `eval` してコマンドを組み直す
  - `wait <url> <name>` だけ URL が先。`restart <role>` は役で受けるので、打ったフォルダで名前が変わる（別のフォルダで打つと見つからない）
  - `stop` は kill するだけで、終わった端末の記録が hc に残り続ける（`hc ls --all` に溜まる）
  - `restart` は端末の札を全部引き継ぐ（hc-bg 以外の札も）
- `portless-switch`（Python、80行）: portless の JSON の切り貼り・fzf の行の組み立て・alias の呼び出しが `main` に混ざる。今の向き先に `●` と `now` の2つの印
- テスト（Python）: sh の偽コマンドを文字列で組み、本文に配管が混ざる

### 目標の物

| 名前 | 知っていること | 知らないこと | 入口 |
|---|---|---|---|
| `hc-bg` の使い方とコマンド | start・wait・restart・stop の手順 | hc の JSON の形 | `hc-bg <command>` |
| `Project` | git のトップのフォルダ、札、役から端末の名前を作る規則（32文字） | hc | `Project.current`、`#terminal_name(role)`、`#label` |
| `Terminal` | hc が覚えている1つの端末（名前・状態・コマンド・場所・札） | どう呼ばれたか | `Terminal.from_hc(hash)` |
| `Hc`（配管） | hc のコマンドと JSON | 名前の規則 | `run`・`kill`・`rm`・`terminals`・`last_lines` |
| `portless-switch` | 選んだ worktree に名前を向ける手順 | portless の JSON の形 | `portless-switch <name>` |
| `Route`・`Portless`・`Fzf` | portless の経路1つ / portless の呼び出し / fzf の呼び出し | 互いの中身 | |

### 段

1. hc-bg を Ruby に書き直す（振る舞いは今のまま。今の Python のテストを通す）
2. hc-bg のテストを minitest に移す
3. hc-bg の入口をそろえる（`wait <名前> <URL>`、`restart <名前>`、`stop` で hc rm、引き継ぐ札は hc-bg だけ）。`.wt.sh` は wt の担当（silk）
4. portless-switch を Ruby に書き直す → テストを移す → `now` を消す
5. 本物で確かめる、読み手の目で読む

## やったこと

- 2cd1ad3 hc-bg を Ruby に書き直し、入口を名前でそろえる（wait <名前> <URL>、restart <名前>、stop は hc rm まで）。テストは scripts/test/hc_bg_test.rb、配管は scripts/test/support/fake_commands.rb
- 8d8a8e8 portless-switch を Ruby に書き直し、`now` を消す。テストは scripts/test/portless_switch_test.rb
- 2852e25 cheatsheet の hc-bg の行を新しい入口に合わせる
- da850c8 読み手の目（新しいエージェントに Rails の開発者として読ませた）で止まった所を直す: 名前（started_by_hc_bg?・live_addresses/all_addresses・pointed_at・proxy_url・worktree_name・ExitLikeCommand）、wait を締め切りの時刻で待つ、使い方にテストの各行を載せる、テストの偽物の名前（replies_by_leading_words・fake_closed_chooser）
- `.wt.sh` の書き換え（wait の引数の順、restart に端末の名前）は silk（wt）が担当

### 二巡目（大きさは仕事に比例させる）

- dfbcb6e 儀式を削る。hc-bg は状態の無い Project・Terminal と、1つだけの Hc・Http のモジュール、Failure を畳み、失敗は abort に。portless-switch は入口が1つなので骨組みをやめ、上から下への手順に（Route・Menu のクラス、Portless・Fzf のモジュール、例外の2クラスを畳む）
- 00f59c1 まで（一巡目の最後）: 骨組みを道具の間でそろえる（cmd_<名前>・最後の rescue・テストは assert 系）、テストの配管を support へ（hc_bg_sandbox.rb・portless_switch_sandbox.rb）

| 道具 | 元 | 一巡目 | 今 |
|---|---|---|---|
| hc-bg | 100 | 206 | 122 |
| portless-switch | 78 | 137 | 78 |

どちらも 1.5倍以内。hc-bg の増えた分は、stop の hc rm、restart を名前でどのフォルダからでも引く探し方、wait を curl でなく Net::HTTP で締め切りまで待つ所


## 確かめたこと

- `/usr/bin/ruby scripts/test/hc_bg_test.rb` → 14 runs, 0 failures。`portless_switch_test.rb` → 9 runs, 0 failures
- 本物の hc で（スクラッチの git フォルダ bgcheck-real、`ruby -run -e httpd` を裏で動かす）: start → `bgcheck-real-web`、wait → 0、`/` から restart → 0（旧 t1n9 finished・新 t1nb live）、答えない URL の wait → 1 と端末の最後の出力、stop → 0 で `hc ls --all --label` が空
- `portless-switch zzz-none` → `portless-switch: no running worktree of http://zzz-none.localhost`、1。引数なし → 使い方、2
- `mise run test` → bg の2本は ok（落ちているのは hooks の comment_check の Python のテストだけ。shelly に伝えた）

## 決めたこと

- 旧の Python の wait のテストは curl と sleep の偽物に頼っていたので、書き直しと同じコミットで minitest に移した（段を1つにまとめた）
- wait は curl をやめ Net::HTTP で確かめる（成功は 400 未満、1回30秒まで、1秒おきに90回）。テストで待ちを短くするため `HC_BG_WAIT_SECONDS` を読む
- restart の端末探しは `hc ls --all` の名前で引き、hc-bg の札がある物のうち一番新しい物。札が無い端末は起動し直さない
- 失敗の文に道具名を付けた（`portless-switch: no running worktree …`）。外のコマンドが失敗したときは、その終了コードで黙って終わる（今のまま）
- portless-switch の見出しの `(now: …, which is not listed)` は残した（並びに無い向き先は ● で示せないため）
- restart は、前の終わった端末の記録を消さない（stop がまとめて消す）
- 使い方の誤りの終了コードは、hc-bg が 1、portless-switch が 2 のまま（今の振る舞い）
- hc read --lines N は画面全体に履歴を足して返す（本物で確かめた）ので、読む行数は 20 にし、終わりから 20 行を取る（旧は 40 を読んで tail 20）

## 残したこと

- 本物の `wt new` → `wt ls` → `wt rm` での hc-bg の通しは silk（wt）の確かめに任せた
- restart で前の終わった端末の記録も消すかは決めていない（今は stop だけが消す）
