# comment

Claude Code が Edit か Write でファイルを書き換えた直後に、comment が、足されたコメントを調べる。
コメントは、名前と構造で表せるので、コードに足さない。外の道具の癖や出力の具体的な例だけは、確かめた上で残せる。
足されたコメントがあると、書き換えは済んだまま、Claude に「消して直す」指示が返る。この指示を「差し戻す」と呼ぶ。

例の読み方: 「差し戻す」の行は、指示が返った書き換え、「通る」の行は、何も返らなかった書き換え。「理由」の行は、直前の「差し戻す」で返る文に含まれる言葉。
書き換えは、`編集 ファイル: 前 → 後` か `書く ファイル: 中身`、前の中身があれば `書く ファイル: 中身 ← 前の中身` と書く。`\n` は改行、`（空）` は空の文字列。
「（別の会話）」を付けた行は、別の会話からの書き換え。ほかは同じ会話。

状態に書かない所は、ファイルが無い状態から始める。

## コードにコメントを足すと、comment は、足した行を示して差し戻す

```hook
差し戻す  編集 a.py: x = 1 → # 一時的な回避策\nx = 1
理由    - # 一時的な回避策
理由    （guardrails/comment の指摘で直す）
理由    1 added comment line(s) sent back
差し戻す  編集 a.py: # 古い説明 → # 新しい説明
差し戻す  書く a.py: #!/usr/bin/env python3\n# 説明\n
```

## 言語ごとのコメントの記号で書かれていても、comment は、足されたコメントを差し戻す

```hook
差し戻す  編集 a.sh: （空） → # 説明
差し戻す  編集 a.rb: （空） →   # 説明
差し戻す  編集 a.rb: （空） → 　# 説明
差し戻す  編集 a.ts: （空） → // 説明
差し戻す  編集 a.tsx: （空） → {/* 説明 */}
差し戻す  編集 a.js: （空） → /**\n * 説明\n */
差し戻す  編集 a.lua: （空） → -- 説明
```

## 拡張子の無いファイルだと、comment は、shebang から言語を見分けて、足されたコメントを差し戻す

```状態
ファイル  wt  #!/usr/bin/env zsh\n
```

```hook
差し戻す  書く wt: #!/bin/sh\n# 説明\n
差し戻す  編集 wt: （空） → # 説明
```

## Write では、comment は、前の中身に無かったコメントだけを差し戻す

```hook
差し戻す  書く a.py: # 前からある\n# 足した\n ← # 前からある\n
理由    - # 足した
理由    1 added comment line(s) sent back
```

## 「理由: 」か「例: 」で始まるコメントを足すと、comment は、1回目だけ、確かめる問いを付けて差し戻す

```hook
差し戻す  編集 a.ts: （空） → // 理由: Safari は 100vh にツールバーを含める
理由    - // 理由: Safari は 100vh にツールバーを含める
理由    quirk of an outside tool that your own code cannot fix
通る    編集 a.ts: // 理由: Safari は 100vh にツールバーを含める → （空）
通る    編集 a.ts: （空） →   // 理由: Safari は 100vh にツールバーを含める
差し戻す  編集 a.sh: （空） → # 例: ~/work/toypo-api
理由    concrete example of an output or a value
通る    編集 a.sh: # 例: ~/work/toypo-api → （空）
通る    編集 a.sh: （空） → # 例: ~/work/toypo-api
差し戻す  編集 b.py: （空） → # 例: 1\n# 理由: A
理由    concrete example of an output or a value
理由    quirk of an outside tool that your own code cannot fix
理由    2 added comment line(s) sent back
```

## 確かめ済みの「理由: 」を、別の行・別のファイル・別の会話で足すと、comment は、もう一度差し戻す

```hook
差し戻す  編集 a.py: （空） → # 理由: A
差し戻す  編集 a.py: （空） → # 理由: B
差し戻す  編集 c.py: （空） → # 理由: A
差し戻す  編集 a.py（別の会話）: （空） → # 理由: A
```

## 「理由: 」と、ふつうのコメントを一緒に足すと、comment は、足した行を1つの返事にまとめて差し戻す

```hook
差し戻す  編集 d.py: （空） → # 説明\n# 理由: A
理由    - # 説明
理由    - # 理由: A
理由    2 added comment line(s) sent back
```

## コメントが増えない書き換えなら、comment は、通す

```hook
通る    編集 a.py: x = 1 → x = 2  \nurl = 'http://example.com'
通る    編集 a.py: # 説明\nx = 1 → if y:\n    # 説明\n    x = 2
通る    編集 a.py: # 説明\nx = 1 → x = 1
通る    書く a.py: # 説明\n ← # 説明\n
```

## shebang と、道具への指示のコメントなら、comment は、通す

```hook
通る    編集 a.sh: （空） → #!/bin/sh\n# shellcheck disable=SC2086
通る    編集 a.py: （空） → # type: ignore\n# noqa: E501\n# -*- coding: utf-8 -*-
通る    編集 a.rb: （空） → # frozen_string_literal: true\n# rubocop:disable Style/Foo
通る    編集 a.ts: （空） → // eslint-disable-next-line\n/* eslint-disable */\n{/* @ts-expect-error */}
通る    編集 b.ts: （空） → /// <reference types="vite/client" />
```

## 行頭の井桁と波括弧が続く Ruby の補間なら、comment は、通す

```hook
通る    編集 a.rb: （空） → text = <<~T\n#{name}さん\nT
差し戻す  編集 b.rb: （空） → # {name}の説明
```

## 文書と設定のファイルなら、comment は、中身を見ずに通す

```hook
通る    書く a.md: # 見出し\n// 説明\n
通る    書く a.json: # 見出し\n// 説明\n
通る    書く a.yml: # 見出し\n// 説明\n
通る    書く a.toml: # 見出し\n// 説明\n
通る    書く .gitconfig: # 見出し\n// 説明\n
通る    書く Brewfile: # 見出し\n// 説明\n
```

## 使い方を聞かれると、comment は、何をする hook かを1行目に出す

```状態
```

```console
$ hook comment --help | head -1
hook - guardrails/comment の Claude Code PostToolUse hook（Edit|Write）。編集で足された行のコメントを差し戻す。
```
