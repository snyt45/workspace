# edit

Claude Code が Edit・Write・NotebookEdit でファイルを書き換える直前に、edit が、そのファイルを書き換えてよいかを調べる。
リポジトリの一番上に `.gate` があるリポジトリでは、gate を開き、gate の範囲の中のファイルだけを書き換える。
gate は、小さなまとまりの直しを、ユーザーが ok を出したときだけコミットする道具で、`gate start` で開き、触ってよい範囲を決める。範囲は `gate widen` で足せる。
止める書き換えは実行されず、Claude に理由が返る。どのリポジトリのファイルかは、書き換えるファイルの場所で決める。会話の作業フォルダでは決めない。
Bash の `sed` などによる書き換えは、edit には見えない。範囲の外の変更は、`gate check` が見つける。

例の読み方: 「止まる」の行は実行されない書き換え、「通る」の行はそのまま実行される書き換え。「理由」の行は、直前の「止まる」で Claude に返る文に含まれる言葉。
行は `道具 ファイル` の形で、ファイルはリポジトリの外のフォルダ（作業場）からの場所。

どの例も、次の状態から始める。会話の作業フォルダは、`.gate` の無い別のリポジトリ `other`。
リポジトリ `repo` に、`app/a.txt`・`doc/readme.txt`・`claude/.claude/settings.json` がコミットしてある。
状態に「`.gate  ある`」と書かなければ、`repo` に `.gate` は無い。状態に「`gate  開いている  <範囲>`」と書かなければ、gate は開いていない。

## .gate があるリポジトリで gate が開いていないと、edit は、ファイルの書き換えを止め、gate start で開くように返す

```状態
.gate  ある
```

```hook
止まる  Edit repo/app/a.txt
理由    gate start
止まる  Write repo/app/new.txt
止まる  NotebookEdit repo/app/notes.ipynb
```

## gate が開いていて範囲の外のファイルだと、edit は、書き換えを止め、gate の名前と範囲と gate widen を返す

```状態
.gate  ある
gate  開いている  app/**
```

```hook
止まる  Edit repo/doc/readme.txt
理由    gate「step」
理由    app/**
理由    gate widen
```

## gate が開いていて範囲の中のファイルだと、edit は、書き換えを通す

```状態
.gate  ある
gate  開いている  app/**
```

```hook
通る    Edit repo/app/a.txt
通る    Write repo/app/new.txt
通る    NotebookEdit repo/app/notes.ipynb
```

## まだ無いフォルダのファイルだと、edit は、ある親のフォルダまで上がって、範囲の中か外かを見る

```状態
.gate  ある
gate  開いている  app/**
```

```hook
通る    Write repo/app/new/deep/x.txt
止まる  Write repo/doc/new/deep/x.txt
理由    gate「step」
```

## .gate が無いリポジトリなら、edit は、gate が開いていなくても書き換えを通す

```hook
通る    Edit repo/app/a.txt
通る    Write repo/doc/new.txt
```

## git が無視するファイルや、リポジトリの外のファイルなら、edit は、書き換えを通す

```状態
.gate  ある
.gitignore  tmp/
除外  scratch.txt
```

```hook
通る    Write repo/tmp/x.txt
通る    Write repo/scratch.txt
通る    Edit outside/a.txt
止まる  Write repo/doc/new.txt
```

## .git の中のファイルだと、edit は、gate が開いていても書き換えを止める

```状態
.gate  ある
gate  開いている  app/**
```

```hook
止まる  Edit repo/.git/gate.json
理由    .git の中
```

## リンク越しに書き換えるとき、edit は、リンク先の本物の場所で、リポジトリと範囲を決める

`home/.claude/settings.json` が、`repo/claude/.claude/settings.json` へのリンクである場合

```状態
.gate  ある
gate  開いている  app/**
リンク  home/.claude/settings.json  repo/claude/.claude/settings.json
```

```hook
止まる  Edit home/.claude/settings.json
理由    claude/.claude/settings.json
理由    gate widen
```

範囲に `claude/**` を足した場合

```状態
.gate  ある
gate  開いている  app/**  claude/**
リンク  home/.claude/settings.json  repo/claude/.claude/settings.json
```

```hook
通る    Edit home/.claude/settings.json
```

## worktree のファイルだと、edit は、worktree ごとの gate を見て、書き換えを止める

`repo` の gate は開いているが、worktree の gate は開いていない場合

```状態
.gate  ある
gate  開いている  app/**
worktree  ある
```

```hook
通る    Edit repo/app/a.txt
止まる  Edit worktree/app/a.txt
理由    gate start
```

## 入力が壊れているとき、edit は、理由を標準エラー出力に1行出して、止めずに終わる

```console
$ echo 'JSON ではない' | hook
edit/hook: unexpected character: 'JSON' at line 1 column 1
(exit 1)
```

## 使い方を聞かれると、edit は、何をする hook かを1行目に出す

```console
$ hook --help | head -1
hook - guardrails/edit の Claude Code PreToolUse hook（Edit・Write・NotebookEdit）。gate の外の書き換えを止め、理由を stderr に出して exit 2。
```
