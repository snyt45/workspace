# チートシート

## Zsh

| キー/コマンド | 説明 |
|---------------|------|
| `ide` | レイアウト選択（herdr-app のペインで実行。分割はいつも半分ずつ） |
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
| `wt new/rm <branch>`・`wt start/stop [branch]`・`wt ls`・`wt cd [branch]` | worktree を作る・消す、サーバーを起動する・止める（branch 省略は今いるチェックアウト。メインも使える）・並べる（`wt ls` はメインが先頭、`wt_log` が `.wt.sh` の出力の場所、`state` が今サーバーが待ち受けているかで running・stopped・partial。partial は落ちている物が `down` に出る）・移る。herdr の中なら `new`・`rm` は space も開け閉めする。出る `url` は決まった名前で、最後に起動したものに向く。止めると、残っている中で一番新しく起動したものに戻る（使い方は `wt --help`） |
| `.wt.sh` を置く | 約束は `wt --help`（toypo-api は `docker-compose.override.yml` も `.git/info/exclude` へ） |
| `hc-bg start/wait/restart/stop` | 渡された名前（例: `feat-a-rails`）の裏の端末を、いまのフォルダ（git のトップ）の札を付けて起動する・URL の応答を待つ・同じコマンドで起動し直す（例: `hc-bg restart feat-a-rails`、どのフォルダでも動く）・まとめて止めて hc から消す（`hc-bg --help` で使い方）。`.wt.sh` が使い、端末へのつなぎ方は `wt ls` に出る |
| `peek [-r \| -o] [<名前か番号>]` | hc の端末に attach して、別の space の画面を横のペインに映す（打てる・大きさはこのペインに合う・つなぐ前の3000行までスクロールで読める）。`-o` は見るだけ（打っても届かず大きさも変えない）、`-r` は今までの出力を nvim で読み取り専用に開く。引数なしは fzf（claude の端末だけ。状態・経過・名前・役・space・内容、下に画面の終わり。リードの下に同じ space の作業者、自分は出ない。Ctrl+/ で画面の出し入れ）。例: `peek wren`・`peek -o wren`・`peek -r wren`。抜けるのは Ctrl+\（JIS は Ctrl+¥）、端末は動いたまま |
| `reads` | エージェントが示したファイルの履歴を fzf で選び（新しい順。経過・示した相手の名前・題、右に中身の頭。100桁未満では隠れ、Ctrl+/ で出す）、Markdown と画像はこのペインの場所に herdr のプレビューで出す（`q` でシェルに戻る）。HTML と PDF は `open`、ほかは `nvim -R`。消えたファイルは（消えた）。`reads add` は comark の Markdown（`.md`）を、部品と Mermaid を描いた、CSS を中に入れた1枚の HTML にして写す。`/tmp` の下の物と `reads.css` を読む HTML も写しを取る（`reads.css` は中に入る）。履歴は `~/.local/state/reads.tsv` で、エージェントが `reads add` で足す（[show-file](../claude/.claude/skills/show-file/SKILL.md)） |
| `portless-switch [<name> [<worktree> \| <url> \| --stopped <worktree>]]` | `http://<name>.localhost` の向き先を変える。引数なしで一覧、`<name>` だけなら fzf。例: `portless-switch api.toypo feat-a`・`portless-switch api.toypo http://localhost:3000`（フロントは `web.toypo`・`lma.toypo`） |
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

Spaceman：`Option+]` / `Option+[` で次 / 前のワークスペースへ移る。`Option+Shift+]` / `Option+Shift+[` はウィンドウを送って付いていく。

Spaceman：Slack・Obsidian・Claude・herdr・Gather は、`Option+数字` でそのワークスペースへ移ると、起動していなければ起動し、していれば前面に出る（`[[workspaces]] launch`）。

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
| タブの nvim を開閉 | `Cmd+Enter` |
| nvim で開いているファイルの位置で、ツリーにキーボードを移す | `Cmd+Shift+E` |
| エージェントが触ったファイルを新しい順に出す（`Enter` で nvim に開く。入力でリポジトリ全体をあいまい検索） | `Cmd+O` |
| Helm を開閉 | `Cmd+I` |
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
| Chrome | `Option+B` |
| Herdr | `Option+H`（Spaceman のフォーカス移動とぶつかる） |
| Obsidian | `Option+O` |
| PLaMo翻訳 | `Option+P` |
| Slack | `Option+S` |

## herdr-app (herdr-nvim)

タブごとに常駐する nvim。ファイルツリーは nvim 内の snacks（`,e`）を使う。

herdr-app のキーは「よく使うキー」にまとめている。

## nvim から Claude に頼む

`n` は今の行、`x` は選んだ行。`,M` `,s` `,S` は `n` だけ。入力欄（`✦` は聞く、`❯` は Claude Code へ）は `Enter` で送り、`Shift+Enter`（か `Ctrl+J`）で改行、`Esc` で取り消し。

| キー | モード | 説明 |
|------|------|------|
| `,k` | n/x | 別の Claude（`claude -p`）に説明してもらう。答えは行の下のカード（↗ ASIDE）に出て、下のコードは押し下がる。答えのある行でもう一度打つとカードに入れる |
| `,K` | n/x | 同じ行について、質問を打って別の Claude に聞く |
| カードの中 | n | `x` か `q` で消す、`i` で同じ会話の続きを頼む（指示と答えが積まれる）、`a` で聞いた行の参照と指示を Claude Code に送る、`,k` `,K` `,a` `,A` `,m` で元の窓へ戻る |
| `,a` | n/x | 同じタブの Claude Code に、行の参照（`path:行`）と指示をすぐ送る（submit する。2つ以上いれば選ぶ） |
| `,A` | n/x | `path:行` だけを Claude Code の入力欄に入れる（送らない） |
| `,m` | n/x | 行にコメントを付けて溜める（行の下に ❯ のカード。同じ行でもう一度打つと編集） |
| `,M` | n | 溜めたコメントの一覧（編集・削除） |
| `,s` | n | 溜めたコメントをまとめて Claude Code に送る（送ったら消える） |
| `,S` | n | 溜めたコメントをまとめて入力欄に貼るだけ（送らない。貼ったら消える） |

## Spaceman

タイル型のウィンドウマネージャー。macOS の操作スペースは使わず、1つのデスクトップの中でワークスペースを切り替える。

キーは「よく使うキー」にまとめている。

ワークスペースの置き場所（1〜6 はメインのディスプレイ、7〜10 は2台目）:

1つの画面に置くアプリは2つまで。Chrome は組み合わせの数だけウィンドウを開く。

| ワークスペース | アプリ |
|------|------|
| 1 | Chrome |
| 2 | Chrome + herdr-app |
| 4 | Claude |
| 7 | Obsidian |
| 8 | Slack |
| 9 | Gather |

Chrome はプロファイルを見分けられないので、手で送る。ほかは `config.toml` のルールで自動で送る。Obsidian + herdr-app の時は、Obsidian を `Option+Shift+2` で送る。

- Window overlay：`Option+Shift` を押したままにすると、ポインタの下のウィンドウにメニュー（float・pin・最大化・入れ替え・ワークスペースへ送る）が出る
- ⌘Tab switcher：`Cmd+Tab` で全ワークスペースのウィンドウを切り替える。長押しで一覧が出る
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
| `vaf` → `,A` | | メソッド全体の参照を Claude Code の入力欄に入れる |
| `vaf` → `,m` | | メソッド全体にコメントを付ける |

### 今いる場所の表示 (treesitter-context)

画面の一番上の行がどのクラス・メソッドの中かを、定義行を上に2行まで残して示す（背景色つき）。1行目がクラス、2行目がメソッド。3段以上あるときは外側から削る。カーソルが画面の一番上の行にあるときは、その行を隠さないよう出ない。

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
| `,R` | n | カーソル下の単語でgrep |

### その他の検索 (snacks.picker)

| キー | モード | 説明 |
|------|------|------|
| `,o` | n | 最近使ったファイル (snacks) |
| `,b` | n | バッファ一覧 (snacks) |
| `,gs` | n | git status (snacks) |

### LSP

| キー | モード | 説明 |
|------|------|------|
| `gd` | n | 定義ジャンプ |
| `C-w gs` | n | 横分割して定義ジャンプ |
| `C-w gv` | n | 縦分割して定義ジャンプ |
| `gy` | n | 型定義ジャンプ |
| `grr` | n | 参照一覧（Neovim 標準） |
| `K` | n | ホバー  |
| `gl` | n | diagnostic |
| `grn` | n | 名前を変える（Neovim 標準） |
| `gra` | n/v | 直しの候補（コードアクション。Neovim 標準） |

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

### Git (gitsigns)

| キー | モード | 説明 |
|------|------|------|
| `]c` | n | 次の変更箇所へ |
| `[c` | n | 前の変更箇所へ |
| `,gb` | n | blame表示 |
| `,ga` | n | 現在のファイルをstage (git add) |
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

コミット履歴（`vdh` / `,gh`）:

| キー | 説明 |
|------|------|
| `<C-A-d>` | カーソルのコミットを `vd` と同じ画面（左にファイル一覧）で開く。コマンドなら `:DiffviewOpen <hash>^!` |

差分画面:

| キー | 説明 |
|------|------|
| `g<C-x>` | 1画面 unified（既定）と左右2画面を切り替え |
| `zo` / `zR` | 折りたたまれた変更のない部分を開く |

- hunk 単位で unstage するには、Staged changes のファイルを開き、右側（stage 済みの内容）で `do` → `:w`
- 差分ウィンドウから別ファイルへは `gd` できない（`E1513`）。`C-w gv` で分割して飛ぶ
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
| `g ps` | git push（新しいブランチは origin に同じ名前で作る。`push.autoSetupRemote`） |
| `g bc` | fzfでブランチを選んでcheckout |
| `g fixup` | fzfでコミットを選んでfixupコミット作成 |
