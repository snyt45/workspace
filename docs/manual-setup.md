# 手動セットアップガイド

このドキュメントは、自動化できない設定項目をまとめたものです。  
`mise run setup` 実行後に、このガイドに従って設定を行ってください。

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

- ホットキー設定（Option+Space）
- Spotlight のホットキーを無効化

#### Slack

- 各ワークスペースにサインイン

#### Zoom

- ビデオ: ミーティング参加時にビデオをオフ
- オーディオ: ミーティング参加時にマイクをミュート
- 背景とエフェクト: ぼかしに設定

#### 1Password

1Passwordアプリを開いてアカウントにログイン

## 🖥️ 開発環境

### dotfiles の中の Ruby

`mise.toml` の `[tools] ruby` は、dotfiles の中で打つ `ruby` と、.rb を nvim で開いたときの ruby_lsp が使う。道具は Homebrew の Ruby（`#!/opt/homebrew/opt/ruby/bin/ruby`）で動くので、Homebrew の Ruby の版が上がったら、`mise.toml` の版も同じにする。`mise run tools` で入り、ruby-lsp は `~/.default-gems` から一緒に入る。入っていなければ `cd ~/.dotfiles && gem install ruby-lsp` を打つ。

### herdr-app の mod

自分の mod・テーマ・背景は、herdr-mods のリポジトリの `install.sh` が入れる。dotfiles はそのリポジトリと版（コミット）を `herdr-mods.txt` に1行で持つ。`mise run herdr-mods` を打つ（`mise run setup` にも入っている）。入れたコミットは `~/.config/herdr-app/.herdr-mods/` に控え、同じなら入れ直さない。レイアウト・キー・設定は dotfiles に残り、リンクで入る。

### cxgo（OpenCode Go）

`cxgo` は Claude Code を OpenCode Go 経由で起動する。鍵は環境変数 `OPENCODE_GO_KEY` か macOS の Keychain から読む。作業者や herdr が立てるリードは環境変数を受け取らないので、次の1回だけ Keychain に入れる（値は対話で聞かれ、画面や履歴に残らない）:

```sh
security add-generic-password -a "$USER" -s OPENCODE_GO_KEY -w
```

### ハーネス

ハーネスを使う前に、README の「4. setup の前に2つ」のとおりに準備し、`mise run setup` を流す。
