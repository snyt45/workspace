# setup の磨き（2026-12-12 の夜）

担当: shelly（t1n4）。計画は `2026-12-12-polish.md`。

## 診断

いま頭に置く物と絡まり:

- `mise.toml` — setup・system・tools・packages・link・herdr-mods の6タスク。テストを流す入口が無く、テストは11本がそれぞれ別の打ち方（`python3 -B -m unittest discover -s …`）を冒頭のコメントに書いている
- `scripts/link/link.sh`（zsh）— リンクを張る・消し残しを掃除する・一覧を書く・数える、が1本の while の中に溶けている。`${dest:h}`・`${EXCLUDE[(Ie)…]}`・`*(N/)` の zsh 記法で止まる
- `scripts/herdr-mods/herdr-mods.sh`（sh）— 一覧を読む・取ってくる・入れ済みかを見る・Herdr を起こす・失敗の振り分けが、ヒアドキュメントの while に溶けている。最後に link.sh を呼ぶ（keys.json の実ファイル化を戻すため）
- `scripts/portless-proxy/install.sh`（sh）— plist を写して launchctl で入れ直す。if と待つ while がある
- `scripts/system.sh`・`scripts/macos.sh`（zsh）— コマンドを上から打つだけ。`||` で「入っていなければ」を2か所
- テストは Python の unittest。setUp に一時フォルダ・偽のコマンドの配管が混ざり、本文が読みにくい

目標の物:

| 名前 | 知っていること | 知らないこと | 入口 |
|---|---|---|---|
| `scripts/run_tests.rb` | テストのファイルの見分け方（`*_test.rb`・`test_*.py`）と、それぞれの走らせ方 | 各テストの中身 | `mise run test` |
| `scripts/link.rb` | パッケージのファイルを `$HOME` の同じ場所へリンクする決まり、外すフォルダ、前回の一覧 | herdr・mise | `mise run link` |
| `scripts/herdr_mods.rb` | `herdr-mods.txt` の1行の意味、入れ済みの控え、Herdr を起こして待つこと | 部品の中身・入れ方の中身 | `mise run herdr-mods` |
| `scripts/system.sh`・`macos.sh`・`portless-proxy/install.sh` | 打つコマンドの並び | — | `mise run system` |

小さな段:

1. `mise run test` と `scripts/run_tests.rb`（テストつき）
2. link.sh を Ruby に書き直す（今の Python のテストを通したまま）
3. herdr-mods.sh を Ruby に書き直す（同上）
4. link・herdr-mods のテストを minitest に移し、Python のテストを消す
5. README・mise.toml の記述をそろえる
6. 読み手の目で読む

## やったこと

- a01f7df `mise run test` と `scripts/run_tests.rb`（テスト7本）。README に1行
- 2c0d0c4 `link.sh`・`herdr-mods.sh` を `scripts/link.rb`・`scripts/herdr_mods.rb` に書き直す。今の Python のテストを新しい道具に向けたまま通した
- 6e886fc テストを `scripts/test/link_test.rb`・`herdr_mods_test.rb` に移す（配管は `support/sandbox.rb`・`support/herdr_mods_world.rb`）。「~/.config/herdr-app に入れたら最後に link.rb を走らせる」の守りを足した
- eec0e0e `scripts/portless-proxy/install.sh` を `install.rb` にし、偽の launchctl のテストを足す
- bd5a7e8 link.rb の小さな整理
- a532863 読み手の目（新しいエージェントに Rails の開発者として読ませ、14件）で直す。リードの決めた骨組み（main は振り分け → `cmd_<名前>` → 物 → 配管 → 最後の `rescue Failure`）にそろえ、使い方に終了コードと実際の決まりを書いた。テストの配管は `support/` の world（link・herdr_mods・launchctl・run_tests）へ出した
- Python のテスト（test_link.py・test_herdr_mods.py）を消す `git rm` は、共有の index に載ったまま bg の 8d8a8e8 に入った（中身は正しい。以後は `git commit -- <ファイル>` で出す）

## 確かめたこと

- `mise run test`（01:37）→ 14 files, 1 failed（落ちたのは comment_check だけ。下の「残したこと」）。setup の4本は全部 ok
- 壊して止まるか: link.rb の `NOT_LINKED` を空に → link_test が1件落ちる。herdr_mods.rb の link.rb 呼び出しを消す → herdr_mods_test が1件落ちる
- link.sh と link.rb を、本物の dotfiles と一時の HOME で並べて実行 → 出力（並べ替えて）と一覧のファイルが一致
- 本物の `mise run link`（書き直しの後と a532863 の後の2回）→ OK=130 NG=0 PRUNED=0。links.txt は並び順だけ変わった（名前順になった）
- 壊して止まるか（a532863 の後）: herdr_mods.rb の link.rb 呼び出しを消す → 「keys.json をリンクに戻す」のテストが落ちる
- `zsh -n scripts/system.sh`・`zsh -n scripts/macos.sh` → 文法 OK（走らせていない）

## 決めたこと

- Ruby に書き直した道具は `.rb` を付け、`scripts/` の直下に置く（link・herdr_mods・run_tests）。フォルダ1つに1本だけの形をやめた。portless-proxy は plist と並ぶのでフォルダのまま
- テストの置き場は `scripts/test/`、配管は `scripts/test/support/`。run_tests.rb は git の一覧（未追跡も含む）から `*_test.rb`（support の下は除く）と `test_*.py` を拾い、1ファイル1プロセスでリポジトリのトップから走らせる。Python は PATH の `python3` のまま（今までの打ち方と同じ）
- 失敗の文は `道具名: 文` で、終了コードは 1（リードの決め）。herdr-mods の「入れ方が失敗しました」は `herdr_mods.rb: <名前>: 入れ方が失敗しました` に変わった。ほかの出力・ファイルの形は今のまま
- herdr_mods.rb は、PATH に herdr-app が無ければ Herdr を待たない（前の sh と同じ。書き直しで一度抜けていた）
- link.rb の OK の行と links.txt は、名前順に並ぶ（前は find の順で決まっていなかった）
- `system.sh` の `gh auth status || gh auth login` などの `||` は、「済んでいれば飛ばす」の2か所だけなので、シェルのまま残す
- （リードの指示で改める）`system.sh` の `${0:h}/…` は `./scripts/…` にした。mise のタスクは、サブフォルダから打ってもリポジトリの直下で動く（一時の mise.toml に `pwd` のタスクを置き、サブフォルダから `mise run` → 直下が出た）。macos.sh は説明のコメントを手順を言う echo にし、ホットコーナーの for はほどいた（6eab6a2）
- mise.toml の順番の理由のコメント2行は、`mise tasks` に出る description へ移した
- `scripts/test_nvim_keys.py` は nvim と Lua を相手にするテストで、Python のまま run_tests.rb から流す

## 残したこと

- `claude/.claude/hooks/comment_check/test_comment_check.py` が落ちる（前からある）。PATH の `python3` が `/usr/bin/python3`（3.9）だと、comment_check.py の `str | None` が TypeError になる。hook の本番も `python3 ~/.claude/hooks/...` で呼ぶので、Claude Code から見える PATH によっては hook が毎回落ちている可能性がある。hooks の担当（boulder）が hooks を Ruby に書き直して解消する
- 本物の `mise run herdr-mods` は打っていない。`~/.config/herdr-app/.herdr-mods/herdr-mods` の控えは `1de2734…` で、`herdr-mods.txt` の `7f31973…` と違う。打つと herdr-mods.txt の版に入れ替わる（手元のキャッシュに 7f31973 が無く、どちらが新しいかは確かめていない）。持ち主が版を確かめてから打つ

## 二巡目（大きさは仕事に比例させる。計画の決めたこと 8）

setup と「ほか」の道具をまとめて書く。外から見える振る舞いとテストの it の文は変えていない（install はシェルに戻したので、下の1件だけ）。

| 道具 | 元 | 一巡目 | 今 | 形 |
|---|---|---|---|---|
| `bin/bin/git-bc` | 9 | 62 | 12 | 上から手順だけ。失敗は `abort "git-bc: …"` |
| `bin/bin/git-fixup` | 8 | 56 | 12 | 同上 |
| `bin/bin/obs` | 6 | 35 | 8 | 同上 |
| `scripts/portless-proxy/install.sh` | 15 | 67（install.rb） | 15 | 元のシェルに戻した |
| `bin/bin/ide` | 101 | 170 | 121 | 入口が3つあるので main で振り分け。表はハッシュ、手順はメソッド数個。クラス・モジュールなし |
| `scripts/link.rb` | 76 | 186 | 91 | main と手順のメソッドだけ |
| `scripts/herdr_mods.rb` | 54 | 182 | 88 | 同上 |
| `scripts/run_tests.rb` | なし | 114 | 44 | 同上 |

1.5倍を超える物:
- herdr_mods.rb（1.6倍）: 使い方（11行、`--help` で出す）と、`--help`・知らない引数の振り分けを足した。元の sh は同じ約束を先頭のコメント7行に書いていた。残りは Ruby の `end` の行

変えた振る舞いと理由:
- git-bc が `fix-HEADER` のような名前のブランチも並べる: 元は `grep -v HEAD` で、名前に HEAD を含むブランチまで消していた。外したいのは `remotes/origin/HEAD -> …` と切り離した HEAD の行だけ
- git-bc・git-fixup は、git のリポジトリの外なら fzf を開かずに 1 で終わる: 元は git のエラーの後に空の fzf が開き、閉じるまで何が起きたか分からなかった
- 失敗の文に道具名を付ける（`ide:`・`obs:`・`git-bc:`・`herdr_mods.rb:` など）: 計画の決めたこと 3（`道具名: 文`）。どの道具が言ったかが、ほかの出力に混ざっても分かる
- install.sh は、一巡目で足した `--help`・知らない引数の扱いと「道具名つきの失敗の文」をやめ、元のとおり launchctl の失敗でそのまま止まる。テストは「--help」の it を外し、失敗の it を「そこで止まる」にした

確かめたこと:
- `mise run test` → `20 files, 0 failed`
- ide の `--preview`: 元の zsh 版と4つのレイアウトで diff → 全部同じ
- link.rb を一時の HOME と本物の dotfiles で実行 → `合計: OK=139 NG=0 PRUNED=0`
- ide を本物で: `herdr-app do space.new --name idecheck --folder <一時フォルダ> --focus false --argv '["sh","-c","…/bin/bin/ide grid-full > ide.log 2>&1; …"]'` → ide.log は `exit=0`。`herdr-app ls` で idecheck の space のタブに端末が7つ（絵の term 0〜6 の数）、ls の並びは t1nn・t1ns・t1nt・t1nv・t1np・t1nq・t1nr で、作った順（4・5・6 の段が先）ではなく、絵の読み順（term 0 → 1 → … → 6）と同じ。ただし ls にペインの位置や大きさは出ないので、高さの比までは確かめていない。`hc ls` で7つとも cwd は一時フォルダ。`herdr-app status` の表示中の space は持ち主の物のまま。最後に `herdr-app do space.close --id <idecheck の id> --confirmed true` → `{"ok": true}`、ls から消えた
