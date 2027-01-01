# チートシート

何をしたい時に、何を打つか。仕組みと例外は各コマンドの `--help` を読む。

## Zsh

| キー/コマンド | 説明 |
|---------------|------|
| `ide` | ペインをレイアウトに分ける（`ide --help`） |
| `Ctrl + r` | 履歴検索 (fzf) |
| `z <dir>` | ディレクトリ移動 (zoxide) |
| `zi` | ディレクトリ選択 (zoxide) |
| `g` | git |
| `lz` | lazygit |
| `lzd` | lazydocker |
| `v` | nvim |
| `vd` | nvim +DiffviewOpen |
| `vdh` | nvim +DiffviewFileHistory |
| `cx` | Claude Code |
| `wt new <branch>` / `wt rm <branch>` | worktree を作る / 消す（`wt --help`） |
| `wt start [branch]` / `wt stop [branch]` | サーバーを起動する / 止める |
| `wt ls` | worktree とサーバーの状態を並べる |
| `wt cd [branch]` | worktree に移る |
| `.wt.sh` | サーバーの起動・停止の手順を置くファイル。dotfiles の `repos/` に置く（約束は `~/.dotfiles/harness/tools/wt/wt-sh.md`） |
| `hc-bg start/wait/restart/stop` | 裏の端末でプログラムを動かす（`hc-bg --help`） |
| `peek-agent [<名前>]` | 別の space の端末を、このペインに映す（`peek-agent --help`） |
| `agent-files` | AI が見せたファイルと報告の一覧から選んで開く。ページは端末の中で開き、Ctrl+O でいつものブラウザへ、Ctrl+Q で閉じる（`agent-files --help`） |
| `portless-switch [<name>]` | `http://<name>.localhost` の向き先を変える（`portless-switch --help`） |
| `obs <file>` | ファイルを Obsidian で開く |

## よく使うキー（ウィンドウ・ペイン・アプリ）

修飾キーで層を分ける:

- `Option`：Mac のウィンドウ（Spaceman）、アプリを開く（Raycast）
- `Ctrl+T` の後：herdr-app のペイン・タブ・スペース
- `Cmd`：herdr-app の道具

文字は動作でそろえる: `H/J/K/L` は移動、`Shift+H/J/K/L` は入れ替え、`Shift+F` は最大化。

### ウィンドウ（Spaceman）とペイン（herdr-app）

| 動作 | Spaceman | herdr-app |
|------|------|------|
| フォーカス移動 | `Option+H/J/K/L` | `Ctrl+T` → `h/j/k/l`、`Cmd+Option+矢印` |
| 入れ替え | `Option+Shift+H/J/K/L` | `Ctrl+T` → `Shift+H/J/K/L`、`Cmd+Option+Shift+矢印` |
| 最大化 | `Option+Shift+F` | `Ctrl+T` → `f`、`Cmd+Shift+Enter` |
| 大きさ | `Option+-` / `Option+=` | `Cmd+Ctrl+H/J/K/L` |
| 分割（右 / 下） | なし | `Ctrl+T` → `v` / `s`、`Cmd+D` / `Cmd+Shift+D` |
| 閉じる | なし | `Ctrl+T` → `q`、`Cmd+Shift+W` |
| 並べる向きを変える | `Option+/` | なし |
| タイルから外す | `Option+Shift+Space` | なし |

### ワークスペース（Spaceman）とスペース（herdr-app）

| 動作 | Spaceman | herdr-app |
|------|------|------|
| 番号で選ぶ | `Option+数字` | `Ctrl+数字` |
| 次 / 前 | `Option+]` / `Option+[`、3本指で左右にスワイプ | `Cmd+Option+]` / `[` |
| 直前へ戻る | `Option+Tab` | なし |
| ウィンドウを送る | `Option+Shift+数字`、`Option+Shift+]` / `[`（付いていく） | なし |
| 新しく作る | なし | `Ctrl+T` → `Shift+N`、`Cmd+N` |
| 閉じる | なし | `Ctrl+T` → `Shift+D` |
| 名前を変える | なし | `Ctrl+T` → `Shift+W`、`Shift+F2` |

### タブ（herdr-app）

| 動作 | キー |
|------|------|
| 番号で選ぶ | `Ctrl+T` → `数字`、`Cmd+数字` |
| 次 / 前 | `Ctrl+T` → `n` / `p`、`Cmd+Shift+]` / `[`、`Ctrl+Tab` |
| 新しく作る | `Ctrl+T` → `c`、`Cmd+T` |
| 閉じる | `Ctrl+T` → `Shift+X`、`Cmd+W` |
| 名前を変える | `Ctrl+T` → `,`、`F2` |
| エージェントの次 / 前 | `Ctrl+T` → `a` / `Shift+A`、`Cmd+]` / `Cmd+[` |

### herdr-app の道具

| 動作 | キー |
|------|------|
| nvim と、Markdown・画像のプレビューを行き来する | `Cmd+I` |
| Goto | `Cmd+P`、`Ctrl+T` → `w` |
| コマンドパレット | `Cmd+Shift+P` |
| ターミナル内を検索 | `Cmd+F` |
| サイドバー | `Cmd+B`、`Ctrl+T` → `b` |
| レイアウトの切り替え | `Cmd+Shift+L` |
| 設定 / ヘルプ | `Cmd+,` / `Cmd+/`、`Ctrl+T` → `Shift+S` / `?` |

### アプリを開く（Raycast）

| 動作 | キー |
|------|------|
| ランチャー | `Option+Space` |
| クリップボードの履歴 | `Cmd+Ctrl+V` |
| Claude | `Option+C` |
| Gather | `Option+G` |
| Chrome | `Option+B` |
| Herdr | `Option+H` |
| Obsidian | `Option+O` |
| PLaMo翻訳 | `Option+P` |
| Slack | `Option+S` |

## nvim から Claude に頼む

`n` は今の行、`x` は選んだ行。入力欄は `Enter` で送り、`Shift+Enter`（か `Ctrl+J`）で改行、`Esc` で取り消し。

| キー | モード | 説明 |
|------|------|------|
| `,k` | n/x | 別の Claude に説明してもらう（答えは行の下のカード） |
| `,K` | n/x | 同じ行について、質問を打って聞く |
| カードの中 | n | `x` か `q` で消す、`i` で続けて頼む、質問の行の Enter で答えを開け閉め、`a` で Claude Code に送る |
| `,a` | n/x | 同じタブの Claude Code に、行の参照と指示を送る |
| `,A` | n/x | 行の参照を Claude Code の入力欄に入れる（送らない） |
| `,m` | n/x | 行にコメントを付けて溜める（同じ行でもう一度打つと編集） |
| `,M` | n | 溜めたコメントの一覧（Enter 付けた行へ移る / Ctrl+e 移って直す / Ctrl+x 消す / Tab で複数選ぶ） |
| `,s` | n | 溜めたコメントをまとめて送る |
| `,S` | n | 溜めたコメントをまとめて入力欄に貼る（送らない） |

## Spaceman

- `Option+Shift` 長押し：ポインタの下のウィンドウのメニュー（float・pin・最大化・入れ替え・ワークスペースへ送る）
- `Cmd+Tab`：全ワークスペースのウィンドウを切り替える
- Chrome は手で送る（`Option+Shift+数字`）。Obsidian + herdr-app の時も Obsidian を `Option+Shift+2` で送る。1つの画面に置くアプリは2つまで
- 設定：`spaceman/Library/Application Support/Spaceman/config.toml` をファイルで直す（保存するとすぐ効く）。`spaceman config set` などで書くと、リンクが普通のファイルに置き換わる
- 書き方の確認：`spaceman config-check "$HOME/Library/Application Support/Spaceman/config.toml"`
- ディスプレイの割り当て：`[[workspaces]]` の `monitor`（名前は `spaceman displays`）

| ワークスペース | アプリ |
|------|------|
| 1 | Chrome |
| 2 | Chrome + herdr-app |
| 3 | Heptabase |
| 4 | Claude |
| 7 | Obsidian |
| 8 | Slack |
| 9 | Gather |

## Neovim

leader = `,`

### 基本キーマップ

| キー | モード | 説明 |
|------|------|------|
| `Esc` | n | 検索ハイライト解除 |
| `C-^` | n | 前のバッファに戻る |
| `C-o` / `C-i` | n | ジャンプ履歴を戻る / 進む |
| `,x` | n | バッファを閉じる |
| `,c` | n | 現在のファイルパスをコピー |
| `,cc` | v | ファイルパス + 選択コードをコピー |
| `,t` | n | 水平分割でターミナルを開く |
| `Esc Esc` | t | ターミナルモードを抜ける |
| `,lz` | n | Lazygit 起動 (snacks) |

### メソッド・クラス単位の操作 (treesitter-textobjects)

| キー | モード | 説明 |
|------|------|------|
| `af` / `if` | v/o | メソッド全体 / 中身 |
| `ac` / `ic` | v/o | クラス全体 / 中身 |
| `]m` / `[m` | n/v/o | 次 / 前のメソッドの先頭へ |
| `vaf` → `,A` | | メソッド全体の参照を Claude Code の入力欄に入れる |
| `vaf` → `,m` | | メソッド全体にコメントを付ける |

### 今いる場所の表示 (treesitter-context)

| キー | モード | 説明 |
|------|------|------|
| `,uc` | n | 画面の上に出るクラス・メソッドの表示を切り替える |

### コメント

| キー | モード | 説明 |
|------|------|------|
| `gcc` | n | 現在行のコメントトグル |
| `gc` | v | 選択範囲をコメント |

### ファイルエクスプローラー (snacks.explorer)

| キー | モード | 説明 |
|------|------|------|
| `,e` | n | エクスプローラー開閉 |
| `l` / `<CR>` | n | ディレクトリに入る / ファイルを開く |
| `h` | n | ディレクトリを閉じる |
| `<BS>` | n | 親ディレクトリへ |
| `a` / `d` / `r` | n | 新規作成 / 削除 / リネーム |
| `c` / `m` / `p` | n | コピー / 移動 / ペースト |
| `H` / `I` | n | 隠しファイル / gitignoreファイル トグル |
| `]g` / `[g` | n | 次/前のgit変更 |
| `]d` / `[d` | n | 次/前の診断 |
| `<leader>/` | n | 配下をgrep |

### 検索 (fff・snacks.picker)

| キー | モード | 説明 |
|------|------|------|
| `,,` | n | ファイル検索 |
| `,r` | n | grep検索 |
| `,R` | n | カーソル下の単語でgrep |
| `,o` | n | 最近使ったファイル |
| `,b` | n | バッファ一覧 |
| `,gs` | n | git status |

### LSP

| キー | モード | 説明 |
|------|------|------|
| `gd` | n | 定義ジャンプ |
| `C-w gs` / `C-w gv` | n | 横 / 縦に分割して定義ジャンプ |
| `gy` | n | 型定義ジャンプ |
| `grr` | n | 参照一覧 |
| `K` | n | ホバー |
| `gl` | n | diagnostic |
| `grn` | n | 名前を変える |
| `gra` | n/v | 直しの候補（コードアクション） |

| コマンド | 説明 |
|----------|------|
| `:lsp restart [client]` | LSP再起動 |
| `:lsp stop [client]` | LSP停止 |
| `:lsp enable [config]` | LSPを有効化 |
| `:lsp disable [config]` | LSPを無効化 |
| `:checkhealth vim.lsp` | LSP状態を確認 |

### 補完 (config/completion.lua)

| キー | モード | 説明 |
|------|------|------|
| `Tab` / `Shift + Tab` | i | 次 / 前の候補。候補が無ければスニペットの次 / 前の欄 |
| `Enter` | i | 確定（何も選んでいなければ先頭） |
| `Ctrl + e` | i | 候補を閉じて行末へ移る（入った文字は残る） |
| `Ctrl + Space` | i | LSP の候補を出す |
| `Ctrl + x` `Ctrl + f` | i | ファイルパスを補完 |

### Git (gitsigns)

| キー | モード | 説明 |
|------|------|------|
| `]c` / `[c` | n | 次 / 前の変更箇所へ |
| `,gb` | n | blame表示 |
| `,ga` | n | 現在のファイルをstage |
| `,go` | n/v | カーソル位置をGitHubで開く |

### Git diff (Diffview)

| キー/コマンド | 説明 |
|------|------|
| `vd` / `vdh` | ターミナルから diff ビュー / コミット履歴を開く |
| `,gg` | 全差分ビューを開く |
| `,gf` | 現バッファの単一ファイル差分を開く |
| `,gh` | コミット履歴を開く |

ファイルパネル内:

| キー | 説明 |
|------|------|
| `-` / `s` | stage / unstage を切り替え |
| `S` / `U` | 全部 stage / 全部 unstage |
| `X` | 変更を破棄して左側の状態に戻す |
| `w` / `C` | ファイルを選択 / 選択を全解除 |
| `H` | 選択したファイル（レビュー済み）を隠す |
| `gL` | このファイルを変えたコミットのメッセージ一覧 |
| `R` | ファイル一覧を読み直す |
| `q` | 閉じる |

| キー | 説明 |
|------|------|
| `<C-A-d>` | （コミット履歴で）カーソルのコミットを `vd` と同じ画面で開く |
| `g<C-x>` | 1画面 unified と左右2画面を切り替え |
| `zo` / `zR` | 折りたたまれた変更のない部分を開く |

- hunk 単位で unstage するには、Staged changes のファイルを開き、右側で `do` → `:w`
- 差分ウィンドウから別ファイルへは `gd` できない。`C-w gv` で分割して飛ぶ
- 崩れたら `:DiffviewRefresh!`、だめなら `q` → `,gg` で開き直す

### レビューモード

| コマンド | 説明 |
|----------|------|
| `:ReviewStart [base]` | いまのブランチと base の差分を Diffview で開く。base を省くと、比べる相手を一覧から選ぶ |
| `:ReviewEnd` | レビューモード終了 + Diffview を閉じる |

### 衝突の解消 (diffconflicts)

1. 衝突したら、ターミナルで `git mergetool` と打つ
2. 左右2画面で開くので、`]c` で違いを全部回り、左を残したい形に直す。右は見るだけ
   - 左には片方の内容が初めから入っていて、`<<<<<<<` は出ない。直し残して `:w` すると、左の内容で解消した扱いになる
3. 全部直したら `:w`。1ファイルだけなら nvim が閉じ、2ファイル以上なら次の衝突ファイルに進む
4. 2ファイル以上の時は、最後に差分の無い1画面になるので `:qa`。直したファイルがもう一度開いて `No conflict markers found.` と出たら、また `:qa`
5. `git merge --continue` か `git rebase --continue`（スタックなら `gh stack rebase --continue`）で続ける

| | 左 | 右 |
|------|------|------|
| merge | 自分のブランチ | 取り込むブランチ |
| rebase | 積み直す先のブランチ | 自分のコミット |

| キー/コマンド | 説明 |
|------|------|
| `]c` / `[c` | 次 / 前の違いへ移る |
| `do` | カーソルのある違い1か所を、右の内容に置き換える（左で打つ） |
| `yy` → `Ctrl + w` `h` → `p` | 両方残す。右の行をコピーし（2行なら `2yy`）、左の入れたい所の上の行で貼る |
| `:cq` | やめて抜ける。merge や rebase は途中のまま残る（丸ごと取り消すなら `git merge --abort` / `git rebase --abort`） |
| `:DiffConflicts` | `git mergetool` の代わりに、nvim で開いている衝突ファイルを左右2画面にする。直した後は自分で `git add` する |

### メッセージ (ui2)

| キー/コマンド | 説明 |
|---------------|------|
| `g<` | 消えたメッセージを pager に開く（`/` で検索、`y` でコピー） |
| `:messages` | メッセージの履歴を pager に開く |

### その他

| キー/コマンド | 説明 |
|------|------|
| `,?` | 登録済みキーマップ一覧を開く（選択で実行） |
| `]q` / `[q` | 次 / 前のquickfix項目 |
| `,q` / `,Q` | quickfixリストのトグル / クリア |
| `C-w s` / `C-w v` | 水平 / 垂直分割 |
| `C-w x` | 隣のウィンドウと入れ替え |
| `C-w H / J / K / L` | ウィンドウを指定方向の端に移動 |
| `mm` | ズームトグル |
| `zM` / `zR` | 全て折りたたむ / 展開 |
| `zc` / `zo` | カーソル位置を折りたたむ / 展開 |
| `:Mason` | LSPサーバ管理 |
| `:ConformInfo` | フォーマッタ設定の確認 |

## GitHub (snacks.gh)

PR/Issue buffer 内:

| キー | 動作 |
|------|------|
| `<CR>` | アクションメニュー |
| `i` | タイトル/本文を編集 |
| `a` | コメント追加（コメント上なら返信、diff行上ならインライン） |
| `c` / `o` | Close / Reopen |
| `<C-s>` | （編集・コメント入力の窓で）送信 |

## Git

| コマンド | 説明 |
|----------|------|
| `g s` | git status |
| `g l` | ログ (50件、カラー付き) |
| `g ps` | git push（新しいブランチは origin に同じ名前で作る） |
| `g bc` | fzfでブランチを選んでcheckout |
| `g fixup` | fzfでコミットを選んでfixupコミット作成 |
