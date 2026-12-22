---
name: terminal-output
description: "道具や hook が端末に出す結果・状態・エラー・使い方の1行と、返事の中の状況の1行を、短い英語で書く決まり。端末に出す文・エラー・メッセージ・使い方を書くとき、頼まれなくても使う。"
---

# terminal-output

端末に出す定型の文は、短い英語で書く。足した行に日本語の出力が残ると、`check-terminal-output` が gate check で止める。

## 英語にする物

- 道具や hook が端末に出す結果・状態・エラー・使い方の1行（標準出力・標準エラー・hook が返す理由）
- 返事の中の状況の1行（例:「Status: 4 working · 2 pending」）

## 日本語のままにする物

- AI への指示の文
- 人が読む文書と、返事の本文
- アプリの画面の文

コードの識別子と、`理由:`・`例:` の印はそのままにする。

## 例

```ruby
puts "review failed: 3 required findings"   # 良い
puts "レビューが不合格: 必須の指摘が3件"      # 悪い
```
