# 夜の作業の結果（2026-12-12）

## 結論

- wt・hc-bg・portless-switch と setup の道具、hook 5本を Ruby（`/usr/bin/ruby` 2.6）に書き直した。どの道具も「使い方 → main → `cmd_` → 物 → 配管」の順で上から読め、`--help`・誤りの出し方・画面の英語がそろった
- テストは minitest の `describe` / `it`（日本語の振る舞い）に移し、support は土台の `Sandbox` 1つと、それを継ぐ `<道具>Sandbox` 14 個になった
- 読む順: `docs/wt.md` → `wt --help` → `bin/bin/wt` の上の部分（USAGE と `cmd_`）→ `scripts/test/wt_test.rb`

## 見方

- 全部の差分: `git diff before-polish-2026-12-12..`（94 ファイル、+4711 / −2723）。コミットは 77、main にだけ。push はしていない
- テスト: `mise run test` → `20 files, 0 failed`
- 各担当の記録: `docs/plans/polish-{wt,bg,setup,hooks,rest}.md`、初見の読み手の記録: `polish-coldread.md`・`polish-coldread-2.md`

## 道具ごとの前後

| 道具 | 前 | 今 | テスト（前 → 今） |
|---|---|---|---|
| `bin/bin/wt` | sh 252 行 | Ruby 353 行 | Python 33 → `wt_test.rb` 36・`wt_recipes_test.rb` 7 |
| `bin/bin/hc-bg` | sh 100 | Ruby 113 | Python 12 → 14 |
| `bin/bin/portless-switch` | Python 78 | Ruby 83 | Python 9 → 12 |
| `bin/bin/ide` | zsh 101 | Ruby 121 | なし → 8 |
| `obs`・`git-bc`・`git-fixup` | bash 6・9・8 | Ruby 13・17・17 | なし → 4・9（2本で） |
| `scripts/link.rb` | zsh 76（link.sh） | Ruby 88 | Python 7 → 8 |
| `scripts/herdr_mods.rb` | sh 54 | Ruby 89 | Python 7 → 9 |
| `scripts/run_tests.rb`（`mise run test`） | なし | Ruby 44 | なし → 6 |
| `portless-proxy/install.sh` | sh 15 | sh 15（戻した） | なし → 3 |
| hook comment_check・reply_check・guard_bash・quiz_grade・obsidian_link | Python/sh 126・104・49・59・18 | Ruby 169・109・47・81・23 | Python 15・19・20・0・0 → 17・22・17・7・3 |

## 持ち主の代わりに決めたこと（やめたいときの戻し方）

- 分岐のある道具は Ruby にする。戻すなら `git show before-polish-2026-12-12:<パス>` で元のファイルを出せる
- `#!/usr/bin/ruby`（macOS の 2.6、標準ライブラリだけ）。mise の shim を通らない。戻すなら shebang を変える
- `mise.toml` の ruby 3.3.14 は nvim の ruby-lsp 用だけ（76a2b3b）。要らなければ `[tools]` の行を消す
- `wt free-port <port>`: toypo-api のポート探しを wt に移し、3つのポートを別々に選ぶ（前は同じずらし幅）。戻すなら toypo-api の `.wt.sh` に計算を戻す
- `wt name` は24文字までに切る。端末の名前は `.wt.sh` が `"$work_name-<役>"` で付け、hc-bg は渡された名前で動く（`start <name>`・`wait <name> <url>`・`restart <name>`・`stop`）
- 道具が画面に出す文は短い英語（hook が Claude に返す文は日本語のまま）。使い方の1行目は「道具 - 一言」、引数の誤りは「道具: usage: …」で exit 1
- portless-switch の誤りの終了コードを 2 → 1 に、fzf を閉じたら何も出さず 1
- `settings.json` の `autoContinueAtUsageLimit: true`（f9a3142）。要らなければ行を消す
- hook の登録は Ruby の版に切り替えた（`settings.json` の command）
- テストの support は `scripts/test/support/sandbox.rb` を hooks の support も `require_relative` で継ぐ

## 変えた振る舞い（外から見えるもの）

- `wt new`・`wt ls` の `url` は開いて使える URL（`http://web.toypo.localhost`・`http://api.toypo.localhost`）になり、`switch`（`portless-switch web.toypo` など）が足された。lma は作業名つきの URL のまま
- `wt --help`（`-h`）を足した。`.wt.sh` の約束の正本はここ。`wt help` はやめた。知らないコマンドは USAGE 全体でなく1行
- `wt copy-from-main` は飛ばしたファイルをログに1行出す
- hc-bg の入口が名前で受ける形になり、`stop` は止めた端末の記録も消す（`hc rm`）。`wait` は curl でなく Ruby で確かめる
- portless-switch の画面から `now` が消えた（今の向き先は `●` だけ）
- git-bc は名前に HEAD を含むブランチも並べる。git-bc・git-fixup はリポジトリの外なら fzf を開かず 1。obs はフォルダの無いパスも正しく開く。git-fixup の短い hash は git が出す長さのまま
- link.rb の OK の行と links.txt は名前順。失敗の文はどの道具も「道具名: …」
- system.sh・macos.sh の表示は英語
- reply_check は壊れた入力で落ちず、stderr に1行出して exit 0

## 決めてほしいこと・やってほしいこと（重い順）

1. メインの `.env` の確認: toypo-api の `CORS_ORIGIN=http://web.toypo.localhost`、toypo4store-web の `VITE_API_URL=http://api.toypo.localhost/api/v2/`（`url` と `switch` の形はこれが前提。中身は見ていない）
2. herdr-mods の版の食い違い: 控えは `1de2734…`、`herdr-mods.txt` は `7f31973…`。`mise run herdr-mods` は打っていない。版を確かめてから打つ
3. nvim の診断（`polish-rest.md`）: `tiny-cmdline` の `targets`、挿入モードの `Ctrl+e`、prettierd が無い、など
4. statusline と、スキルのスクリプト（nihongo・code-evidence・essence・lead の pick_name）を Ruby にするか、テストを足すか（`polish-rest.md` の「朝に決めること」）
5. zsh の履歴の設定と `.zshrc.d` の読む順（同上）
6. push はしていない。中身を見てから push する

## 確かめていないこと

- ブラウザでのログイン（作業名なしの URL を switch で向けた後）は見ていない
- portless-switch は持ち主の名前（api.toypo・web.toypo・lma.toypo）では打っていない（確かめ用の名前 pswcheck だけ）
- `mise run herdr-mods`・`system.sh`・`macos.sh` は走らせていない（シェルは文法の検査だけ）
- 確かめた本物: toypo4store-web と toypo-api で `wt new` → `wt ls` → 応答 → `hc-bg restart` → `wt rm`（最後は wtcheck-end・wtcheck-end-api）、toypo-lma-builder でも同じ（wtcheck-lma。作業名つきの URL は 200）。終わった後、端末・コンテナ・ボリューム・portless の経路・ブランチは 0 件。hook はこのセッションで Ruby の版が動いて差し戻しを出していた
- portless-switch の本物: 確かめ用の名前 pswcheck で2つのサーバー（a・b）を立て、b を選ぶと `http://pswcheck.localhost` が b に届き（exit 0）、次は ● が b に付き、a を選ぶと a に届き、Esc では向き先が変わらず exit 1。終わった後、alias・端末・経路は 0 件
