# チートシート

## Zsh

| キー/コマンド | 説明 |
|---------------|------|
| `ide` | レイアウト選択（herdr・herdr-app のペインで実行。herdr-app は比率指定なしで半分ずつ） |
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
| `obs <file>` | ファイルを Obsidian で開く（Claude が vault にノートを新しく作ると自動で開き、開き直し用に `! obs "..."` を返す） |

## よく使うキー（ウィンドウ・ペイン・アプリ）

修飾キーで層を分ける:

- `Option`：Mac のウィンドウ（Spaceman）、アプリを開く（Raycast）
- `Ctrl+T` の後：herdr-app のペイン・タブ・スペース
- `Cmd`：herdr-app の道具

文字は動作でそろえる:

- `H/J/K/L`：移動
- `Shift+H/J/K/L`：入れ替え
- `Shift+F`：最大化

### ウィンドウ（Spaceman）とペイン（herdr-app）

| 動作 | Spaceman | herdr-app |
|------|------|------|
| フォーカス移動 | `Option+H/J/K/L` | `Ctrl+T` → `h/j/k/l`、`Cmd+Option+矢印` |
| 入れ替え | `Option+Shift+H/J/K/L` | `Ctrl+T` → `Shift+H/J/K/L`、`Cmd+Option+Shift+矢印` |
| 最大化 | `Option+Shift+F` | `Ctrl+T` → `f`、`Cmd+Shift+Enter` |
| 大きさ | `Option+-` / `Option+=`（50px） | `Cmd+Ctrl+H/J/K/L`（境目を 40px） |
| 分割（右 / 下） | なし | `Ctrl+T` → `v` / `s`、`Cmd+D` / `Cmd+Shift+D` |
| 閉じる | なし | `Ctrl+T` → `q`、`Cmd+Shift+W` |
| 並べる向きを変える | `Option+/` | なし |
| タイルから外す | `Option+Shift+Space` | なし |

### ワークスペース（Spaceman）とスペース（herdr-app）

| 動作 | Spaceman | herdr-app |
|------|------|------|
| 番号で選ぶ | `Option+数字` | `Ctrl+数字` |
| 次 / 前 | 3本指で左右にスワイプ | `Cmd+Option+]` / `[` |
| 直前へ戻る | `Option+Tab` | なし |
| 送る | `Option+Shift+数字`（ウィンドウを） | なし |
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
| タブの nvim を開閉 | `Cmd+E` |
| nvim で開いているファイルの位置で、ツリーにキーボードを移す | `Cmd+Shift+E` |
| エージェントが触ったファイルを新しい順に出す（`Enter` で nvim に開く。入力でリポジトリ全体をあいまい検索） | `Cmd+O` |
| Helm を開閉 | `Cmd+I` |
| lazygit を開閉 | `Cmd+G` |
| Goto | `Cmd+P`、`Ctrl+T` → `w` |
| コマンドパレット | `Cmd+Shift+P` |
| ターミナル内を検索（画面と履歴） | `Cmd+F` |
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
| Ghostty | `Option+T` |
| Chrome | `Option+B` |
| Herdr | `Option+H`（Spaceman のフォーカス移動とぶつかる） |
| Obsidian | `Option+O` |
| PLaMo翻訳 | `Option+P` |
| Slack | `Option+S` |

## Ghostty

| キー | 説明 |
|------|------|
| `Cmd + D` | 垂直分割 |
| `Cmd + Shift + D` | 水平分割 |
| `Cmd + T` | 新規タブ |
| `Cmd + W` | タブを閉じる |
| `Cmd + [` / `Cmd + ]` | ペイン移動 |
| `Cmd + Shift + [` / `Cmd + Shift + ]` | タブ移動 |

### リンク（OSC 8 ハイパーリンク）

| キー | 説明 |
|------|------|
| `Cmd + クリック` | リンクを開く |
## herdr

Prefix = `C-t`。デフォルトから変更したキー:

| キー | 説明 |
|------|------|
| `Prefix - s` | 水平分割（デフォルト `-` から変更） |
| `Prefix - t` | ズーム（デフォルト `z` から変更） |
| `Prefix - q` | ペインを閉じる（デフォルト `x` から変更・確認あり） |
| `Prefix - d` | デタッチ（デフォルト `q` から変更）。再アタッチは `herdr` を実行するだけ |
| `Prefix - ,` | タブ名変更（デフォルト `Shift+t` から変更) |
| `Prefix - a` / `Shift+a` | 次 / 前のエージェントへ移動（デフォルト未割り当て） |
| `Prefix - Shift+s` | 設定画面（`s` を分割に譲ったため移動） |

主なデフォルトキー:

| キー | 説明 |
|------|------|
| `Prefix - v` | 垂直分割 |
| `Prefix - h / j / k / l` | ペイン移動 |
| `Prefix - c` | 新規タブ |
| `Prefix - n / p` | 次 / 前のタブ |
| `Prefix - 1`〜`9` | 番号でタブ移動 |
| `Prefix - Shift+x` | タブを閉じる（確認あり） |
| `Prefix - w` | ワークスペース一覧・切り替え |
| `Prefix - Shift+w` | ワークスペース名変更 |
| `Prefix - Shift+n` | 新規ワークスペース |
| `Prefix - Shift+d` | ワークスペースを閉じる（確認あり） |
| `Prefix - b` | サイドバー表示切替 |
| `Prefix - Shift+r` | 設定リロード |
| `Prefix - g` | goto（ペイン選択オーバーレイ。`hjkl`=ペイン、`↑↓`=workspace、`1-9`=タブ） |
| `Prefix - r` | リサイズモード（`hjkl` で境界移動、`Esc` で抜ける） |

ペインの履歴（Ghostty の検索は herdr が描いている画面しか見えない。履歴の上限は config.toml の `scrollback_limit_bytes` で 100MB にしている）:

| キー/コマンド | 説明 |
|---------------|------|
| `Prefix - e` | 履歴を丸ごと nvim で開く。`/` で検索、`:g/word/` で一致行だけ並べる |
| `Prefix - [` | コピーモード。`?` / `/` で上 / 下へ検索、`n` / `N` で次 / 前、`v` で選択、`y` でコピー、`q` で抜ける |
| `herdr pane read <id> --source recent-unwrapped --lines N` | 履歴を標準出力に出す（grep 用）。`<id>` は `herdr pane list` で確認 |

セッション全体の終了（キーなし・コマンドで行う）:

| コマンド | 説明 |
|----------|------|
| `herdr server stop` | サーバ停止。レイアウトは保存され次回起動で復元、プロセスは再起動 |
| `herdr session delete default` | 保存状態ごと完全削除 |

## herdr-app (herdr-nvim)

タブごとに常駐する nvim。ファイルツリーは nvim 内の snacks（`,e`）を使う。

herdr-app のキーは「よく使うキー」にまとめている。herdr-nvim が開いた nvim の中だけで効くキー:

| キー | モード | 説明 |
|------|------|------|
| `,ac` | n/v | 行・選択範囲にコメント |
| `,al` | n | コメント一覧（`⏎` 編集、`d` 削除） |
| `,as` | n | コメントをまとめてエージェントの入力欄に貼る（送信しない） |
| `,aS` | n | コメントをまとめてエージェントに送る |
| `,ai` | n | `path:行` をエージェントの入力欄に入れる |

## Spaceman

タイル型のウィンドウマネージャー。macOS の操作スペースは使わず、1つのデスクトップの中でワークスペースを切り替える。

キーは「よく使うキー」にまとめている。

ワークスペースの置き場所（1〜5 はメインのディスプレイ、6〜10 は2台目）:

1つの画面に置くアプリは2つまで。Chrome は組み合わせの数だけウィンドウを開く。

| ワークスペース | アプリ |
|------|------|
| 1 | Chrome |
| 2 | Chrome + herdr-app |
| 3 | Chrome + Obsidian |
| 4 | Claude |
| 8 | Slack |
| 9 | Gather |

Chrome はプロファイルを見分けられないので、手で送る。ほかは `config.toml` のルールで自動で送る。Obsidian + herdr-app の時は、Obsidian を `Option+Shift+2` で送る。

- 設定は `spaceman/Library/Application Support/Spaceman/config.toml`。保存するとすぐ効く
- 設定はファイルを直接直す。Spaceman の設定画面や `spaceman config set`・`rules add`・`workspaces assign` で書くと、リンクが普通のファイルに置き換わる
- `spaceman config-check "$HOME/Library/Application Support/Spaceman/config.toml"` で書き方を確かめる
- ディスプレイの割り当ては `[[workspaces]]` の `monitor` で変える（`spaceman displays` で名前を見る）

## Neovim

leader = `,`

### 基本キーマップ

| キー | モード | 説明 |
|------|------|------|
| `Esc` | n | 検索ハイライト解除 |
| `C-^` | n | 前のバッファに戻る |
| `C-o` | n | ジャンプ履歴を1つ前へ戻る (定義ジャンプ/検索など飛んだ後に元へ) |
| `C-i` | n | ジャンプ履歴を1つ先へ進む (`C-o` の逆。`Tab` と同一キー) |
| `,x` | n | バッファを閉じる |
| `,c` | n | 現在のファイルパスをコピー |
| `,cc` | v | ファイルパス + 選択コードをマークダウン形式でコピー |
| `,t` | n | 水平分割でターミナルを開く |
| `Esc Esc` | t | ターミナルモードを抜ける |
| `,lz` | n | Lazygit 起動 (snacks) |

### メソッド・クラス単位の操作 (treesitter-textobjects)

`v` `d` `y` `c` などの後に続けて使う。カーソルがメソッドの外にあれば、先にあるメソッドが対象になる。

| キー | モード | 説明 |
|------|------|------|
| `af` / `if` | v/o | メソッド全体 / 中身（`vaf` で選択、`daf` で削除、`yif` で中身をコピー） |
| `ac` / `ic` | v/o | クラス全体 / 中身 |
| `]m` / `[m` | n/v/o | 次 / 前のメソッドの先頭へ |
| `vaf` → `,ai` | | メソッド全体の参照を Claude の入力欄に入れる（herdr-nvim） |
| `vaf` → `,ac` | | メソッド全体にコメントを付ける（herdr-nvim） |

### 今いる場所の表示 (treesitter-context)

画面の一番上の行がどのクラス・メソッドの中かを、定義行を1行だけ上に残して示す（背景色つき）。メソッドの中ならメソッド、外ならクラス。カーソルが画面の一番上の行にあるときは、その行を隠さないよう出ない。

残す対象は Ruby と TypeScript / TSX / JavaScript ではクラス・メソッド・関数だけ（`queries/<言語>/context.scm`）。ほかの言語はプラグインの既定で、`if` なども残る。

| キー | モード | 説明 |
|------|------|------|
| `,uc` | n | 表示を切り替える |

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

### ファイル検索・grep (fff)

| キー | モード | 説明 |
|------|------|------|
| `,,` | n | ファイル検索 |
| `,r` | n | grep検索 |
| `,rw` | n | カーソル下の単語でgrep |

### その他の検索 (snacks.picker)

| キー | モード | 説明 |
|------|------|------|
| `,o` | n | 最近使ったファイル (snacks) |
| `,b` | n | バッファ一覧 (snacks) |
| `,gs` | n | git status (snacks) |

### コールフロー (features/callflow.lua)

カーソル下の関数に、入口からどう呼ばれてたどり着くかを出す。TS は LSP、Ruby は cymbal（名前で探す）で調べる。

| キー | 場所 | 説明 |
|------|------|------|
| `,ci` | n | 入口までの道筋を全部まとめた木で開く。30本を超えるときは先にピッカーで絞る（関数名・入口のファイル名） |
| `,cu` | n | 直前の木を開き直す（最後に飛んだ行に戻る） |
| `<CR>` / `zc` `zo` / `/` / `q` | 木 | その場所へ / 畳む・開く / 検索 / 閉じる |
| `<CR>` / `<C-t>` | ピッカー | 選んだ道筋を木で開く / 絞り込んだ道筋をまとめた木で開く |

- 一番上の印: `⚠ 同名が多く打ち切り`（Ruby で受け手を推測できない）/ `⚠ 段数の上限`（8段）/ `↺ 再帰` / `（メソッドの外…）`（scope・コールバックの lambda）。印なしは本当の入口
- TS でオブジェクトのプロパティとして書いた関数や、別パッケージからの呼び出しは LSP で取れない。呼んでいる側の関数で `,ci` する
- Ruby の `before_action :foo` のようなシンボル指定の呼び出しは見つからない
- 遅いときは `tmp/storage` などの大量ファイルを疑う（cymbal は .gitignore を見ずに毎回たどる）

### LSP

| キー | モード | 説明 |
|------|------|------|
| `gd` | n | 定義ジャンプ |
| `C-w gs` | n | 横分割して定義ジャンプ |
| `C-w gv` | n | 縦分割して定義ジャンプ |
| `gy` | n | 型定義ジャンプ |
| `gr` | n | 参照一覧 |
| `K` | n | ホバー  |
| `gl` | n | diagnostic |
| `,rn` | n | リネーム |
| `,ca` | n | コードアクション |
| `,cs` | n | ソースアクション |

LSP管理は組み込みコマンドを使う 

| コマンド | 説明 |
|----------|------|
| `:lsp restart [client]` | LSP再起動 |
| `:lsp stop [client]` | LSP停止 |
| `:lsp enable [config]` | LSPを有効化 (現在/今後のバッファ) |
| `:lsp disable [config]` | LSPを無効化 (起動中なら停止) |
| `:checkhealth vim.lsp` | LSP状態を確認  |

### 補完 (config/completion.lua)

入力中に自動で候補が出る（LSP → 今のバッファ → 他のバッファ）。プラグインは使わない。

| キー | モード | 説明 |
|------|------|------|
| `Tab` / `Shift + Tab` | i | 次 / 前の候補 |
| `Enter` | i | 確定（何も選んでいなければ先頭）。import の追加やスニペットの展開もここで行われる |
| `Ctrl + e` | i | 候補を閉じる |
| `Ctrl + Space` | i | LSP の候補を出す |
| `Ctrl + x` `Ctrl + f` | i | ファイルパスを補完 |

### cursortab.nvim (Mercury API)

| キー | モード | 説明 |
|------|------|------|
| `<Tab>` | i | 提案を承認 / 次の編集位置へジャンプ |
| `<S-Tab>` | i | 単語単位で承認 |

`MERCURY_AI_TOKEN` は1Password (`op://Development/inception/credential`) から遅延読み込み。キー変更時は `:CursortabRestart`。

デフォルト無効（節約のため）。使うセッションで `:CursortabToggle` で有効化（セッション毎に必要）。

### Git (gitsigns)

| キー | モード | 説明 |
|------|------|------|
| `]c` | n | 次の変更箇所へ |
| `[c` | n | 前の変更箇所へ |
| `,gb` | n | blame表示 |
| `,ga` | n | 現在のファイルをstage (git add) |
| `,gc` | n | ステージ済みをコミット。下にメッセージ欄が開き、Claude の下書きが1行入る。`:wq` でコミット、`:q!` で取りやめ (features/commit.lua) |
| `,go` | n/v | カーソル位置をGitHubで開く (snacks.gitbrowse) |

### Git diff (Diffview)

ターミナルから起動:

| コマンド | 説明 |
|----------|------|
| `vd` | diffビューを開く |
| `vdh` | コミット履歴を開く |

Neovim内から起動:

| キー | モード | 説明 |
|------|------|------|
| `,gg` | n | 全差分ビューを開く |
| `,gf` | n | 現バッファの単一ファイル差分を開く |
| `,gh` | n | コミット履歴を開く |

ファイルパネル内:

| キー | 説明 |
|------|------|
| `-` / `s` | stage / unstage を切り替え |
| `S` / `U` | 全部 stage / 全部 unstage |
| `X` | 変更を破棄して左側の状態に戻す |
| `w` / `C` | ファイルを選択 / 選択を全解除（`-` `X` などは選択分にまとめてかかる） |
| `H` | 選択したファイル（レビュー済み）を隠す。選択と隠した状態は再起動後も残る |
| `gL` | このファイルを変えたコミットのメッセージ一覧（レビューモードなどコミット範囲のとき） |
| `R` | ファイル一覧を読み直す |
| `q` | 閉じる |

差分画面:

| キー | 説明 |
|------|------|
| `g<C-x>` | 1画面 unified（既定）と左右2画面を切り替え |
| `zo` / `zR` | 折りたたまれた変更のない部分を開く |

- hunk 単位で unstage するには、Staged changes のファイルを開き、右側（stage 済みの内容）で `do` → `:w`
- 差分ウィンドウから別ファイルへは `gd` できない（`E1513`）。`,pd` で覗くか `C-w gv` で分割して飛ぶ
- 崩れたら `:DiffviewRefresh!`（stage 側も読み直す）、だめなら `q` → `,gg` で開き直す

### レビューモード

| コマンド | 説明 |
|----------|------|
| `:ReviewStart [base]` | レビューモード開始 + Diffview 自動起動  |
| `:ReviewEnd` | レビューモード終了 + Diffview を閉じる |

### メッセージ (ui2)

メッセージ・エラー・LSP の進捗は右下に出て、4秒で消える。

| キー/コマンド | 説明 |
|---------------|------|
| `g<` | 消えたメッセージを pager に開く。普通のバッファなので `/` で検索、`y` でコピーできる。別のウィンドウへ移ると閉じる（`Ctrl + k` など） |
| `:messages` | メッセージの履歴を pager に開く |

### キーマップピッカー

| キー | モード | 説明 |
|------|------|------|
| `,?` | n | 登録済みキーマップ一覧を開く（選択で実行） |

### quickfix

| キー | モード | 説明 |
|------|------|------|
| `]q` | n | 次のquickfix項目 |
| `[q` | n | 前のquickfix項目 |
| `,q` | n | quickfixリストのトグル |
| `,Q` | n | quickfixリストをクリア |

### ウィンドウ・バッファ操作

| キー | モード | 説明 |
|------|------|------|
| `C-w s` | n | 水平分割 |
| `C-w v` | n | 垂直分割 |
| `C-w x` | n | 隣のウィンドウと入れ替え |
| `C-w H / J / K / L` | n | ウィンドウを指定方向の端に移動 |
| `mm` | n | ズームトグル (カレントを縦横最大化 / もう一度で等分に戻す) |

### 折りたたみ

| キー | モード | 説明 |
|------|------|------|
| `zM` | n | 全て折りたたむ |
| `zR` | n | 全て展開 |
| `zc` | n | カーソル位置を折りたたむ |
| `zo` | n | カーソル位置を展開 |

### ツール管理

| コマンド | 説明 |
|----------|------|
| `:Mason` | LSPサーバ管理 |
| `:ConformInfo` | フォーマッタ設定の確認 |

## GitHub (snacks.gh)

PR/Issue buffer内のキーマップ:

| キー | 動作 |
|------|------|
| `<CR>` | アクションメニュー |
| `i` | タイトル/本文を編集 |
| `a` | コメント追加 (コメント上なら返信、diff行上ならインラインコメント) |
| `c` | Close |
| `o` | Reopen |

編集/コメント入力のscratchウィンドウ内:

| キー | 動作 |
|------|------|
| `<C-s>` | 送信 (ノーマル/インサート両対応) |

## Git

| コマンド | 説明 |
|----------|------|
| `g s` | git status |
| `g ds` | git diff --staged (ステージ済みの差分表示) |
| `g l` | ログ (50件、カラー付き) |
| `g bc` | fzfでブランチを選んでcheckout |
| `g ls` | fzfでコミットを選んでshow (プレビュー付き) |
| `g fixup` | fzfでコミットを選んでfixupコミット作成 |

## jj (Jujutsu)

git の上で動く、変更を「小さなまとまりを順に積んだもの」として扱う道具。同じリポジトリを git と共有する。

考え方（git との違い）:

| jj | 意味 |
|----|------|
| 変更 (change) | 小さなまとまり1つ。中身は git のコミットだが、確定するまで何度でも直せる |
| `@` | 今いる変更。作業ツリーそのもの。`git add` は要らず、ファイルを書くと `@` に入る |
| 積み重ね | 変更は下から順に積む。下を直すと、上が自動で付け替わる |
| 衝突 | 付け替えで噛み合わなくなった変更に印が付く。止まらないので、あとで直せる |

見る:

| コマンド | 説明 |
|----------|------|
| `jj st` | 今いる変更と、その中身 |
| `jj log` | 変更の積み重ねを図で見る |
| `jj diff -r <変更>` | その変更だけの差分 |
| `jj show <変更>` | その変更の説明と差分 |

積む・直す:

| コマンド | 説明 |
|----------|------|
| `jj git init` | 今のフォルダで使い始める（git のリポジトリと共有） |
| `jj describe -m "<説明>"` | 今いる変更に説明を付ける |
| `jj new` | 今の上に、空の変更を積む（次のまとまりを作り始める） |
| `jj edit <変更>` | その変更に移る。直すと、上に積んだ変更が自動で付け替わる |
| `jj prev --edit` / `jj next --edit` | 1つ下 / 上の変更に移る |
| `jj squash` | 今いる変更の中身を、1つ下の変更に入れる |
| `jj split <ファイル>` | 今いる変更から、そのファイルを別の変更に分ける（ファイルの途中で分けるには `-i`） |

別の案を試す・戻す:

| コマンド | 説明 |
|----------|------|
| `jj new <変更> -m "<別の案>"` | その変更の上に、別の案を枝分かれさせる |
| `jj abandon <変更>` | その変更を捨てる（別の案をやめるとき） |
| `jj undo` | 直前の操作を取り消す。繰り返すと1つずつ戻る |
| `jj op log` | 操作の履歴 |

1つのファイルを複数の変更に分けるには、順に作る: 一部を書く → `jj describe` → `jj new` → 続きを書く。
変更を選ぶと（`jj edit`）、git からは「その変更だけが未コミット」に見えるので、nvim の `,gg` でその変更だけの差分が出る。

まだ試していない: ブランチに確定させる（`jj bookmark`）、push（`jj git push`）。

## wtp (Worktree Plus)

| コマンド | 説明 |
|----------|------|
| `wtp add <branch>` | 既存ブランチから worktree 作成 |
| `wtp add -b <branch>` | 新規ブランチで worktree 作成 |
| `wtp list` | worktree 一覧 (git worktree list 準拠) |
| `wtp cd <branch>` | worktree へ移動 (シェル統合有効時) |
| `wtp cd` / `wtp cd @` | メイン worktree へ戻る |
| `wtp remove <branch>` | worktree を削除 |
| `wtp remove --with-branch <branch>` | worktree とブランチを一括削除 |
| `wtp exec <branch> -- <cmd>` | 指定 worktree でコマンド実行 |

設定ファイル:

- `.wtp.yml` は dotfiles の `wtp/work/<repo>/` で管理し、`mise run link` で各リポジトリへリンク (リポジトリ側は `.git/info/exclude` に追加)
- worktree 内の DB は `docker compose up` 後に `rails db:create db:migrate db:seed` を手動実行 (hook で流すとメイン側の共有 DB に当たる)
