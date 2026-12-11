# dotfiles

## 前提条件

- MacBookPro(M4)
- macOS 27 系

## 構成

| レイヤー | ツール |
|----------|--------|
| エージェントマルチプレクサ | herdr / herdr-app |
| エディタ(CLI) | Neovim |
| Git UI (TUI) | lazygit / lazydocker |
| PRレビュー | diffview-plus.nvim + gitsigns |
| AIコーディング | Claude Code (`cx`) |
| シェル | zsh + pure |
| 検索 | fzf, ripgrep, fd |
| バージョン管理 | mise |
| シークレット管理 | 1Password CLI |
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
- guard_bash の本番の語を、見本から作る（無いか空のあいだは、Claude Code の Bash が全部止まる。書き方は [手動セットアップガイド](docs/manual-setup.md) の「Claude Code の本番ガード」）

```sh
cp claude/.claude/hooks/guard_bash/production-words.sample claude/.claude/hooks/guard_bash/production-words
# 開いて、見本の例を本物のクラスタ名・AWS アカウント ID に書き換える
```

### 5. セットアップ

```sh
cd $HOME/.dotfiles
mise trust
mise run setup
```

Herdr をまだ一度も開いていない Mac では、`herdr-mods` が Herdr を裏で開いて待つ。それでも動かないときは、Herdr が要る物（herdr-nvim）だけ飛ばして終わる。Herdr を開いてから `mise run herdr-mods` を打つと入る。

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
| `mise run herdr` | herdr の Claude Code 統合のインストール |
| `mise tasks` | タスク一覧表示 |

## シンボリックリンクの仕組み

`scripts/link/link.sh` は「src配下の全ファイルを同じ相対パスでファイル単位リンクし、srcから消えたものはdest側の切れたリンクを掃除する」処理（`link_tree` / `prune_links`）だけで構成される。

- dotfiles直下のディレクトリは `EXCLUDE`（`docs` `scripts`）以外すべて `$HOME` へリンクされる（stow規約: 各パッケージは `$HOME` 相対パスで配置）
- スキル: `claude/.claude/skills/` に置き、`~/.claude/skills` へリンクする（外部由来は vendor 方式: 上流からコピーして取り込み、更新は再コピー）
  - ツールが自分で `~/.claude/skills` に入れるスキルは dotfiles に置かない。同じパスに二重にリンクされるため
- 注意: Claude Code が settings.json を保存すると symlink が実体化することがある。`mise run link` で再リンクする（差分があれば先に dotfiles へ取り込む）

## mise (ランタイムバージョン管理)

| コマンド | 説明 |
|----------|------|
| `mise install` | .tool-versionsに従ってランタイムインストール |
| `mise use node@24` | Node.js 24を使用 |
| `mise ls` | インストール済みランタイム一覧 |
| `mise run <task>` | タスク実行 |
