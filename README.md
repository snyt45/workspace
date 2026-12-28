# dotfiles

## 前提条件

- MacBookPro(M4)
- macOS 27 系

## セットアップ

### 1. リストア手順

1. 消去する前に、次の2つのファイルを Mac の外にコピーし、コピーした先で開けることを確かめる（.gitignore 済みで GitHub に無いため、消去すると作り直しになる。無いファイルは飛ばす）
   - `~/.dotfiles/harness/guardrails/command/production-words`
   - `~/.dotfiles/harness/guardrails/confidential/internal-words`
2. システム環境設定 > 一般 > 転送またはリセット > すべてのコンテンツと設定を消去
3. Mac をアクティブ化するために Wi-Fi を選択し、再起動をクリックします。
4. 再起動後、セットアップアシスタントに従って Mac をセットアップしてください。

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
cd $HOME/.dotfiles
```

### 4. setup の前の準備

- GitHub に SSH の鍵を登録する（非公開の herdr-mods のリポジトリを `git@github.com:` で取るため。登録していないと `mise run herdr-mods` が止まる）
- 消去の前にコピーしたファイルを、元のパスに戻す
  - `~/.dotfiles/harness/guardrails/command/production-words`
  - `~/.dotfiles/harness/guardrails/confidential/internal-words`
- `production-words` を戻していない時だけ、guardrails/command の本番の語を見本から作る（無いか空のあいだは、Claude Code の Bash が全部止まる。`production-words` は .gitignore 済みで GitHub には上がらない。書き方は `production-words.sample` の先頭）

```sh
# 戻した production-words がある時は、打っても上書きしない（-n）
cp -n harness/guardrails/command/production-words.sample harness/guardrails/command/production-words
# 見本から作った時は、開いて、見本の例を本物のクラスタ名・AWS アカウント ID に書き換える
```

- `internal-words` を戻していない時だけ、guardrails/confidential の社外秘の語（公開リポジトリへの commit・push で止める語）を見本から作る（`harness/guardrails/confidential/internal-words` は .gitignore 済み。無いか空なら社外秘は見ない。秘匿情報は gitleaks が常に見る）。書き方は `internal-words.sample` の先頭

### 5. セットアップ

```sh
mise trust
mise run setup
```

終わったら Mac を再起動し、nvim が使う ruby-lsp を入れる（もう入っていても害は無い。再起動の前は mise の Ruby が使われず、別の Ruby に入ってしまう）。

```sh
cd $HOME/.dotfiles && gem install ruby-lsp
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
| `mise run terminal-browser` | terminal-browser を決まった版で `~/.local/share/terminal-browser-dist/` に入れる（SHA-256 を確かめ、起動はしない） |
| `mise run claude-plugins` | Claude Code のプラグインを、`claude/.claude/settings.json` の宣言（`extraKnownMarketplaces` と `enabledPlugins`）どおりに入れる。版を上げる時は `claude plugin update <名前>@<配布元>` |
| `mise run agent-files-render` | `agent-files add` が comark の Markdown を描く道具（`harness/tools/agent-files/render`）を `npm ci` で入れる |
| `mise run harness-gems` | `harness/test/run` が使う RSpec を、`harness/test/Gemfile.lock` の版どおりに Homebrew の Ruby へ入れる |
| `mise run test` | リポジトリのテスト（`*_test.rb`）を全部流す。落ちたファイルの出力を出す |
| `mise tasks` | タスク一覧表示 |

## シンボリックリンク

`mise run link` で張る。どのファイルをどこへリンクするかは `scripts/link.rb --help`。

- スキル: `claude/.claude/skills/` に置く（`harness/skills/` へ移した物は、そこへの相対リンクを置く）。外部由来は vendor 方式で、上流からコピーして取り込み、更新は再コピー
  - `gh-stack` は、`github/gh-stack` の v0.3.0 のタグの `skills/gh-stack` を写した物
  - ツールが自分で `~/.claude/skills` に入れるスキルは dotfiles に置かない。同じパスに二重にリンクされるため
- 注意: Claude Code が settings.json を保存すると symlink が実体化することがある。`mise run link` で再リンクする（差分があれば先に dotfiles へ取り込む）

## ハーネス

ハーネスは、AI が作るコードや文書を、計画を開き、確かめ、コミットして取り込むまでの1本のレールに載せる、モデルの外で動く枠組み。詳しくは [harness/README.md](harness/README.md)。
