# 手動セットアップガイド

このドキュメントは、自動化できない設定項目をまとめたものです。  
`mise run setup` 実行後に、このガイドに従って設定を行ってください。

## 📍 システム設定

なし

## 📦 手動インストールが必要なアプリ

### Amphetamine

スリープ防止アプリ（Mac App Store限定）

- **ダウンロード**: Mac App Store で「Amphetamine」を検索してインストール

### Ankerwork

Anker PowerConf C300 Web カメラ用アプリ

- **ダウンロード**: https://us.ankerwork.com/pages/download-software
- **選択**: Mac 版をダウンロード

### CleanShot X

高機能スクリーンショット・画面録画ツール

- **ダウンロード**: https://licenses.cleanshot.com/download/cleanshotx
- **備考**: ライセンスキーが必要

### KensingtonWorks

SlimBlade Pro トラックボール用アプリ

- **ダウンロード**: https://www.kensington.com/ja-jp/p/製品/コントロール/トラックボール/slimblade-proトラックボール3/
- **場所**: ページ下部「マニュアル＆サポート」>「Kensington Konnect Trackballs for Mac 1.0.0」

## ⚙️ アプリケーション設定

### 主要アプリ

#### Google Chrome

- 規定のブラウザに設定
- 各アカウントでサインイン
- 設定 > プライバシーとセキュリティ > 広告プライバシー > 広告のトピック > OFF

#### Google 日本語入力

- **入力ソースの設定**
  - システム環境設定 > キーボード > 入力ソース > 編集
    - 「+」で追加:
      - カタカナ（Google）
      - ひらがな（Google）
      - 全角英数（Google）
      - 半角カナ（Google）
      - 英数（Google）
    - 「-」でデフォルトの日本語入力ソースを削除
- **環境設定**
  - 右上の IME アイコン > 環境設定 > 一般
    - スペースの入力: 半角

#### Karabiner Elements

- アプリを起動して権限を許可

#### Scroll Reverser

- **基本設定**
  - アクセシビリティのアクセスを有効化
  - 「Scroll Reverser を動作させる」にチェック
- **スクロール設定**
  - スクロール方向: 縦方向を逆にする（他はオフ）
  - スクロールデバイス: マウスを逆にする（他はオフ）
- **自動起動**
  - アプリ > ログイン時に開始にチェック

#### SlimBlade Pro（KensingtonWorks）

- **ボタン設定**
  - 左上: バック
  - 右上: フォワード
- **ポインター設定**
  - 加速を有効化
  - デフォルトの速度: +2

### その他のアプリ

#### Ankerwork

- 解像度: 720P
- 画角とフレーム: 78°

#### CleanShot X

- 初回設定で macOS のスクリーンショットショートカットを無効化
- Settings > General > Startup: ON

#### Docker Desktop

- 起動後、Settings > General > Start Docker Desktop when you sign in: ON

#### Dropbox

- ファイルの同期方法: ローカル
- PC バックアップ: スキップ

#### Raycast

- ホットキー設定（Cmd+Space など）
- Spotlight のホットキーを無効化

#### Slack

- 各ワークスペースにサインイン

#### Zoom

- ビデオ: ミーティング参加時にビデオをオフ
- オーディオ: ミーティング参加時にマイクをミュート
- 背景とエフェクト: ぼかしに設定

#### 1Password + 1Password CLI

1. 1Passwordアプリを開いてアカウントにログイン
2. Settings > Developer > 「Integrate with 1Password CLI」にチェック
3. CLIの動作確認: `op --version`

シークレットの登録:

1. 1Passwordアプリで新しいアイテムを作成（カテゴリ: APIクレデンシャル）
2. アイテム名はスネークケース（例: `anthropic`）
3. 「認証情報」フィールドにAPIキーを保存

シークレット参照URIの確認:

```sh
# アイテム一覧
op item list | grep -i anthropic

# フィールド確認
op item get "anthropic" --format json | jq '.fields[] | {label, type}'

# 値の取得（Touch ID認証が求められる）
op read "op://Development/anthropic/credential"
```

参照URIは `op://Vault名/アイテム名/フィールド名` の形式。URIはシークレットではないのでgitにコミットして問題ない。

.zshrcでは遅延読み込みで設定済み。初回使用時にTouch IDで認証される。

## 🖥️ 開発環境

### herdr-app の mod

自分の mod・テーマ・背景と、ほかの人の mod（git-graph・herdr-nvim）は、herdr-mods のリポジトリの `install.sh` が入れる。dotfiles はそのリポジトリと版（コミット）を `herdr-mods.txt` に1行で持つ。Herdr を開いた状態で `mise run herdr-mods` を打つ（`mise run setup` にも入っている）。入れたコミットは `~/.config/herdr-app/.herdr-mods/` に控え、同じなら入れ直さない（herdr-nvim のインストーラは、開いている nvim を閉じるため）。レイアウト・キー・設定は dotfiles に残り、リンクで入る。

### Claude Code の本番ガード

`~/.claude/hooks/guard_bash/guard_bash.sh` は、同じフォルダの `production-words` に1行1語で書いた本番の語（クラスタ名・AWS アカウント ID）を含むコマンドを止める。見本の `claude/.claude/hooks/guard_bash/production-words.sample` を同じフォルダの `production-words` に写し、値を書き換えてから `mise run link` する。`production-words` は .gitignore 済みで、GitHub には上がらない。無いか空のあいだは、Claude Code の Bash が全部止まる。
