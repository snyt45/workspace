# dotfiles

## 前提条件

- MacBookPro(M4)
- macOS 27 系

## 構成

| レイヤー | ツール |
|----------|--------|
| エージェントマルチプレクサ | herdr-app |
| エディタ(CLI) | Neovim |
| Git UI (TUI) | lazygit / lazydocker |
| PRレビュー | diffview-plus.nvim + gitsigns |
| AIコーディング | Claude Code (`cx`) |
| シェル | zsh + pure |
| 検索 | fzf, ripgrep, fd |
| バージョン管理 | mise |
| キーリマッパー | karabiner |
| ウィンドウマネージャー | Spaceman |

## セットアップ

### 1. リストア手順

1. システム環境設定 > 一般 > 転送またはリセット > すべてのコンテンツと設定を消去
2. Mac をアクティブ化するために Wi-Fi を選択し、再起動をクリックします。
3. 再起動後、セットアップアシスタントに従って Mac をセットアップしてください。

### 2. 必須インストール

#### Homebrew

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"
```

#### Git + mise

```sh
brew install git mise
```

### 3. リポジトリのクローン

```sh
git clone https://github.com/snyt45/workspace.git $HOME/.dotfiles
```

### 4. setup の前に2つ

- GitHub に SSH の鍵を登録する（非公開の herdr-mods のリポジトリを `git@github.com:` で取るため。登録していないと `mise run herdr-mods` が止まる）
- guardrails/command の本番の語を、見本から作る（無いか空のあいだは、Claude Code の Bash が全部止まる。`production-words` は .gitignore 済みで GitHub には上がらない。書き方は `production-words.sample` の先頭）

```sh
cp harness/guardrails/command/production-words.sample harness/guardrails/command/production-words
# 開いて、見本の例を本物のクラスタ名・AWS アカウント ID に書き換える
```

- guardrails/confidential の社外秘の語（公開リポジトリへの commit・push で止める語）は、見本から作る（`harness/guardrails/confidential/internal-words` は .gitignore 済み。無いか空なら社外秘は見ない。秘匿情報は gitleaks が常に見る）。書き方は `internal-words.sample` の先頭

### 5. セットアップ

```sh
cd $HOME/.dotfiles
mise trust
mise run setup
```

### 6. 手動セットアップ

- [手動セットアップガイド](docs/manual-setup.md)
- [チートシート](docs/cheatsheet.md)

## メンテナンス

### パッケージの一括アップデート

```sh
brew upgrade
```

## dotfilesセットアップ

| コマンド | 説明 |
|----------|------|
| `mise run setup` | 全セットアップ実行 |
| `mise run packages` | Homebrewパッケージインストール |
| `mise run tools` | mise管理ツールのインストール |
| `mise run link` | シンボリックリンク作成（dotfiles 由来の切れたリンクも掃除） |
| `mise run system` | macOS 設定・Rosetta・GitHub 認証・portless の proxy（初回のみ） |
| `mise run herdr-mods` | herdr-app の mod を `~/work/herdr-mods` の今の中身から入れる（無ければ clone する） |
| `mise run gh-extensions` | gh の拡張を `gh-extensions.txt` の版に固定して入れる（`gh pr-artifact` など） |
| `mise run agent-files-render` | `agent-files add` が comark の Markdown を描く道具（`harness/tools/agent-files/render`）を `npm ci` で入れる |
| `mise run harness-gems` | `harness/test/run` が使う RSpec を、`harness/test/Gemfile.lock` の版どおりに Homebrew の Ruby へ入れる |
| `mise run test` | リポジトリのテスト（`*_test.rb`）を全部流す。落ちたファイルの出力を出す |
| `mise tasks` | タスク一覧表示 |

`packages`（`brew bundle`。Brewfile 全体の版が上がる）を呼ぶのは `setup` だけ。ほかのタスクは `wait_for` で、`setup` の中で走る時の順番だけ決めている。単独で打つと、前提の物（`gh` や `npm` など）が無ければ、そのコマンドが「見つからない」と出て止まる。

道具とテストは Homebrew の Ruby（`#!/opt/homebrew/opt/ruby/bin/ruby`、Brewfile の `ruby`）で動くので、`packages` の後でないと動かない。`mise.toml` の ruby は、dotfiles の中で打つ `ruby` と、nvim の ruby-lsp が使う。版は Homebrew の Ruby とそろえる。

## シンボリックリンクの仕組み

`scripts/link.rb` は、dotfiles の各パッケージのファイルを `$HOME` の同じ場所へファイル単位でリンクし、dotfiles から消えたファイルの切れたリンクを掃除する。決まりの全部は `scripts/link.rb --help`。

- dotfiles直下のディレクトリは、`scripts/link.rb` の `NOT_PACKAGES`（リンクしないフォルダ）と隠しフォルダ（`.git` など）以外すべて `$HOME` へリンクされる（stow規約: 各パッケージは `$HOME` 相対パスで配置）
- スキル: `claude/.claude/skills/` に置き（`harness/skills/` へ移した物は、そこへの相対リンクを置く）、`~/.claude/skills` へリンクする（外部由来は vendor 方式: 上流からコピーして取り込み、更新は再コピー）
  - `gh-stack` は、`github/gh-stack` の v0.3.0 のタグの `skills/gh-stack` を写した物
  - ツールが自分で `~/.claude/skills` に入れるスキルは dotfiles に置かない。同じパスに二重にリンクされるため
- 注意: Claude Code が settings.json を保存すると symlink が実体化することがある。`mise run link` で再リンクする（差分があれば先に dotfiles へ取り込む）

## ハーネス

ハーネスは、AI が作るコードや文書を、計画を開き、確かめ、コミットして取り込むまでの1本のレールに載せる、モデルの外で動く枠組み。4つの基準（信用できる・価値がある・変更しやすい・理解しやすい）に届くまでを扱う。何をする物かと部品の一覧は [harness/README.md](harness/README.md) にある。
