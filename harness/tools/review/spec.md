# review

review は、成果物が基準に合うかを調べる道具。いま持つのは、足されたコメントを調べる `check-comments` だけ。
`check-comments` は、作業フォルダで、HEAD と違うファイル（新しいファイルも。環境変数 GATE_FILES があれば、そこに並べたファイルだけ）に足されたコメントを、`ファイル:行（コメントの文）` の形で標準エラー出力に出し、終了コード1で終わる。無ければ何も出さず、終了コード0。
「理由: 」「例: 」で始まるコメント、shebang、道具への指示（eslint、rubocop: など）は、足されたコメントに数えない。

どの例も、作業フォルダは git のリポジトリで、`app/a.rb`（`x = 1`）が `first` というメッセージでコミットしてある。

```状態
コミット済み  app/a.rb  x = 1\n
```

## コメントが足されたファイルがあると、review は、ファイルと行を出して失敗で終わる

新しいファイルを `git add -N` した場合

```console
$ printf 'x = 1\n# 説明\n' > app/new.rb
$ git add -N app/new.rb
$ check-comments
app/new.rb:2（# 説明）
(exit 1)
```

## コメントが既存のファイルに足されたとき、review は、足された行だけを出す

```状態
コミット済み  app/b.rb  # 前から\nx = 1\n
```

```console
$ printf '# 前から\nx = 1\n  # 足した\n' > app/b.rb
$ check-comments
app/b.rb:3（# 足した）
(exit 1)
```

## 「理由: 」か「例: 」のコメント、shebang、道具への指示だけが足されたとき、review は、何も出さない

「理由: 」と「例: 」は guardrails/comment の hook が1回確かめる場合

```状態
コミット済み  app/tool.sh  x=1\n
```

```console
$ printf '#!/bin/sh\n# 理由: Safari は 100vh にツールバーを含める\n# 例: ~/work/toypo-api\n# shellcheck disable=SC2086\nx=1\n' > app/tool.sh
$ check-comments
$ echo $?
0
```

## コメントのあるファイルを移すか名前を変えたとき、review は、何も出さない

```状態
コミット済み  app/old.rb  # 前から\nx = 1\n
```

```console
$ mv app/old.rb app/renamed.rb
$ check-comments
$ echo $?
0
```

## 字下げだけを変えたとき、review は、何も出さない

```状態
コミット済み  app/c.rb  # 前から\nx = 1\n
```

```console
$ printf 'if y\n  # 前から\n  x = 1\nend\n' > app/c.rb
$ check-comments
$ echo $?
0
```

## GATE_FILES があるとき、review は、GATE_FILES に並べたファイルだけを調べる

`GATE_FILES` は、環境変数。調べるファイルを1行に1つで並べる場合

```状態
コミット済み  app/b.rb  x = 1\n
```

```console
$ printf '# 持ち込み\n' > app/carried.rb
$ printf 'x = 1\n# 足した\n' > app/b.rb
$ GATE_FILES=app/b.rb check-comments
app/b.rb:2（# 足した）
(exit 1)
$ GATE_FILES=app/carried.rb check-comments
app/carried.rb:1（# 持ち込み）
(exit 1)
$ GATE_FILES= check-comments
$ echo $?
0
```

## 使い方を聞かれると、review は、何をする道具かを1行目に出す

```console
$ check-comments --help | head -1
check-comments - list the comments added since HEAD in this folder's git changes
```
