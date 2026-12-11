# ほかの磨き（2026-12-12 の夜）

担当: shelly（t1n4）。計画は `2026-12-12-polish.md`、リードの指示（t1gk）で、直すのは bin/bin の残りと zsh/ だけ。ほかは診断と「朝に決めること」まで。

## 診断

| 物 | いま | 止まる所 | 今夜 |
|---|---|---|---|
| `bin/bin/ide`（zsh、101行） | レイアウトの表（名前・分け方・絵）を `layout` 関数で積み、`herdr-app ls`／`pane.split` を jq で読み書きする。`--preview` は fzf から自分を呼ぶ入口 | `typeset -A`・`${(s:;:)…}`・`${layouts[(Ie)$1]}`・`<<<`・jq のフィルタ。表と手順と配管が1本に混ざる | Ruby に書き直す |
| `bin/bin/obs`（bash） | パスを絶対にして `obsidian://open?path=` で開く | URL のエンコードに python3 を1行呼ぶ。`$(cd "$(dirname "$1")" && pwd)/$(basename "$1")` | Ruby に書き直す |
| `bin/bin/git-bc`（bash） | ブランチを fzf で選んで checkout | `sed -e 's/.* //' -e 's#remotes/[^/]*/##'`（印と remote の名前を外す決まり） | Ruby に書き直す |
| `bin/bin/git-fixup`（bash） | コミットを fzf で選んで fixup | `cut -c -7`（短い hash を切り出す決まり） | Ruby に書き直す |
| `zsh/.zshrc` と `.zshrc.d/*.zsh`（wt.zsh を除く） | 設定とエイリアスの並び。`history.zsh` だけ zle の関数 | `*.zsh(N)` の glob 修飾、`fc -rln 1`。コメントが「何をするか」を書いている | 振る舞いは変えず、読み方の止まる所だけ直す |
| `claude/.claude/statusline.py`・`statusline-usage.py` | 書式の正本は statusline.py の `usage_pattern()` で、usage はそれを import する（知識は1か所） | 色の計算が数字だけ（`pct * 5.1`）。テストが無い | 直さない |
| `skills/lead/scripts/pick_name.py` | 空いているキャラクター名を1つ返す | `LEAD_CHARACTERS` はテストのためだけの環境変数なのに、テストが無い | 直さない |
| `skills/nihongo/scripts/*.py`（3本、計約890行） | 文の比べ・戻し・読点の間引き | `revert_broken.py` が558行で1本。テストが無い | 直さない |
| `skills/code-evidence/scripts/evidence.py`・`skills/essence/scripts/lint.py` | 照合と検査 | テストが無い | 直さない |
| `skills/doc/scripts/*.py` | 依頼文とページの検査。テストあり（例のフォルダが無いと飛ばす） | `DOC_EXAMPLES` は使い方の外にある環境変数 | 直さない |
| `claude/.claude/workflows/doc.js`・`pr.js` | Workflow の台本（JS でないと動かない） | `args` の形がコメントで書かれている | 直さない |

## 目標の物（今夜の分）

| 名前 | 知っていること | 知らないこと | 入口 |
|---|---|---|---|
| `ide` | レイアウトの表、表の分け方を上から実行する手順 | herdr-app の JSON の形（配管の `HerdrApp` だけが知る） | `ide [レイアウト]`、`ide --preview <レイアウト>`（fzf から） |
| `obs` | パスを Obsidian の URL にする決まり | — | `obs <ファイル>` |
| `git-bc` | `git branch -a` の1行からブランチ名を取り出す決まり | — | `git bc` |
| `git-fixup` | `git log` の1行から hash を取り出す決まり | — | `git fixup` |

小さな段: 今の振る舞いを固めるテスト → 1本ずつ Ruby に → zsh の読み方 → 読み手の目

## やったこと

- cb1f23f 書き直しの前に、ide・obs・git-bc・git-fixup の今の振る舞いを固めるテストを足した（`scripts/test/ide_test.rb`・`obs_test.rb`・`git_pickers_test.rb`、配管は `support/bin_tool_world.rb`。偽の herdr-app・fzf・open と、一時の git リポジトリ）
- 21b09bb 4本を Ruby に書き直した
- 15395aa 読み手の目（新しいエージェントに Rails の開発者として読ませ、12件）で直した。ide の表は名前つきの `Split`、テストの配管は world の引数（`in_a_herdr_pane:`・`fzf_picks:`）へ
- 0ce29c1 zsh/ の「何をするか」のコメントを消し、残す物は `理由:`／`例:` に。`.zshrc` の `*.zsh(N)` を `*.zsh` に
- 09a1838（リードの割り込み）statusline-usage.py が、5h の欄の無いステータス行を読めなかったのを直し、テスト5本を足した（`claude/.claude/test_statusline_usage.py`）。読めなかった画面は 0% の棒でなく、5h の欄そのものが無かった（Claude Code が値を渡さないと statusline.py は欄を出さない）。片方だけある行は、無い方を 0% と読む

## 確かめたこと

- 書き直す前のスクリプトで新しいテストを流す → 全部通る（ide 8・obs 3・git 7）。書き直した後も全部通る
- ide の `--preview` の絵: 前の zsh 版と新しい版を4つのレイアウトで diff → 全部同じ
- `zsh -ic 'git-bc --help; git-fixup -h; obs --help; ide --help'` → 本物の PATH（~/bin のリンク）から4本とも動く
- zsh: 直す前と後で `zsh -ic 'alias; bindkey "^R"; print -l $path; setopt; echo $EDITOR $JAVA_HOME $FZF_DEFAULT_OPTS; whence -w …'` を取り、diff → 同じ。`zsh -n` は全部通り、`zsh -ic exit` → 0、エラーの出力なし
- statusline-usage.py: 直す前の版で新しいテストを流す → 1件落ちる。直した後、t1n2 → `5h 0% 7d 31%`、t189 → `5h 0% 7d 20%`
- 15395aa の後の `mise run test` → `20 files, 0 failed`
- 本物の ide（ペインを分ける）は打っていない。作業者のタブのペインが増え、持ち主の見ている画面が変わるため

## 決めたこと

- 失敗の文は `道具名: …` の形にした（前は道具名なし）。obs の引数なしは `obs: usage: obs <file>` になる
- git-bc は、名前に HEAD を含むブランチ（fix-HEADER）も並べる（前は `grep -v HEAD` で落ちていた）。外すのは `HEAD ->` と `(HEAD …)` の行だけ
- git-bc・git-fixup は、git のリポジトリの外なら fzf を開かずに `git のリポジトリの中で打ってください` で 1 にする（前は空の fzf が開いた）
- obs は、フォルダの無いパスでも正しい絶対パスで開く（前は `cd` が失敗して `/` の直下のパスになっていた）
- git-fixup の短い hash は、git が出した長さのまま使う（前は7文字に切っていた。大きいリポジトリでは8文字以上になる）
- git-bc・git-fixup は、fzf を閉じたら 1 で終わる（前と同じ）
- `history.zsh` の zle の関数（`fc -rln 1`・`CURSOR=${#BUFFER}`）は、zsh でないと書けないので残した
- statusline-usage.py の「無い欄は 0%」の判断は、読む側に置いた（statusline.py の表示は変えない）

## 残したこと

- zsh で読み手が止まった所のうち、振る舞いに触れる物は直していない（下の「朝に決めること」）

## 朝に決めること

- statusline.py・statusline-usage.py を Ruby にするか。するなら、書式の正本（`usage_pattern`）をどちらに置くか。名前とパスが変わると、リードがモデルを選ぶ所（lead スキル）を同時に直す必要がある
- statusline.py は 5h の値が無いと欄を出さない。「欄が無い」を 0% と読むのは、たぶん窓にまだ使用が無いときだけ。0% として欄を出す形にするか
- `skills/lead/scripts/pick_name.py`: `LEAD_CHARACTERS` はテストのためだけの環境変数なのにテストが無い。テストを足すか、環境変数を消すか
- nihongo のスクリプト3本（計約890行、`revert_broken.py` が558行）・`code-evidence/scripts/evidence.py`・`essence/scripts/lint.py` にテストが無い。どれから守りを足すか
- `skills/doc/scripts/` の `DOC_EXAMPLES` が使い方の外にある
- zsh: 履歴の HISTFILE・SAVEHIST を macOS の /etc/zshrc（SAVEHIST=1000）に頼っている。自分で書くか。`HIST_SAVE_NO_DUPS`・`HIST_FIND_NO_DUPS` は `HIST_IGNORE_ALL_DUPS` があればほぼ効かない。消すか
- zsh: `.zshrc.d` を名前順に読む順番（env → tools が shims を前へ → work が最後に PATH を足す）が効いているのに、どこにも書いていない。番号を付けた名前にするか
- zsh: `tools.zsh` で autosuggestions だけ有無を確かめている。`work.zsh` の `JVM_ARGS`（24g）の理由
- `workflows/doc.js`・`pr.js` の `args` の形がコメントで書かれている。Workflow の台本は JS でないと動かないので、形の書き方だけ決める
