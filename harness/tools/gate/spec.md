# gate

gate は、小さな直し1つぶんを、ユーザーに見せた差分と同じ物だけコミットする道具。
使う順は、`gate start` で直しを開き、ファイルを直し、`gate check` で検査して差分を見せ、`gate ok` でコミットする。開いた直しを「まとまり」と呼ぶ。やめるときは `gate abort` を打つ。

言葉の意味:

- 範囲: start で渡す、触ってよいファイルの指定（`app/**` など）。後から `gate widen` で足せる
- 持ち込み: start の時点ですでにあった、コミットしていない変更。まとまりの対象にしない
- --run: start で渡す検査のコマンド。check が実行する
- `.gate`: リポジトリの一番上に置く、触った場所に合う検査の表。1行に「glob コマンド」を書き、状態では `検査の表  glob コマンド` と書く
- 仕様: 部品のフォルダに置く `spec.md`。`## ` で始まる行が規則。gate が知っている仕様の形はこれだけで、`spec.md` が無い部品は仕様が無い物として扱う

例の読み方: `$` の行が打ったコマンド、続く行が画面に出た物。`(exit 1)` はコマンドが失敗で終わったこと。
`> /dev/null` は、失敗した check が出す差分の表示を省いて、失敗の理由だけを見せる。
`<hash>` は、毎回変わるコミットの番号の短い形。`検査: <コマンド> (<秒>秒)` の `<秒>` は、毎回変わる検査にかかった時間。`secret-sample` は、秘密情報に見える偽の1行を出す。

どの例も、次の状態から始める。作業フォルダは git のリポジトリで、下のファイルが `first` というメッセージでコミットしてある。
`parts/clock/spec.md` と `parts/old/spec.md` には、規則が2つずつあり、見出しは `規則1`、`規則2`。`規則30` と付けたファイルは、規則が30ある。`parts/legacy/legacy_spec.rb` は、spec.md ではない古い形の仕様。

```状態
コミット済み  app/a.txt
コミット済み  app/b.txt
コミット済み  app/c.txt
コミット済み  doc/readme.txt
コミット済み  parts/clock/clock
コミット済み  parts/clock/spec.md
コミット済み  parts/old/spec.md
コミット済み  parts/legacy/legacy_spec.rb
```

## 範囲とメッセージを渡して start すると、gate は、まとまりを開いて範囲を表示する

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
```

## 範囲に入る部品に spec.md があるとき、gate は、start で、部品ごとに規則の見出しを出す

```console
$ gate start step 'parts/clock/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: parts/clock/**）
仕様 parts/clock/spec.md
  規則1
  規則2
```

## spec.md が無い部品のとき、gate は、start で、規則を出さない

```console
$ gate start step 'parts/legacy/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: parts/legacy/**）
```

## 親のフォルダにも仕様があるとき、gate は、start で、範囲に入る子の部品の規則だけを出す

親のフォルダ `parts` にも spec.md がある場合

```状態
コミット済み  parts/spec.md
コミット済み  parts/clock/spec.md
```

```console
$ gate start step 'parts/clock/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: parts/clock/**）
仕様 parts/clock/spec.md
  規則1
  規則2
```

## 作業フォルダから消えている spec.md の部品は、gate は、start で、規則を出さない

```状態
コミット済み  parts/clock/spec.md
コミット済み  parts/old/spec.md
```

```console
$ rm parts/clock/spec.md
$ gate start step 'parts/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: parts/**）
持ち込み（対象外）: parts/clock/spec.md
仕様 parts/old/spec.md
  規則1
  規則2
```

## 規則が10を超えるとき、gate は、start で、部品ごとの規則の数と見方だけを出す

規則が30ある部品がある場合

```状態
コミット済み  parts/big/spec.md  規則30
コミット済み  parts/clock/spec.md
コミット済み  parts/old/spec.md
コミット済み  parts/legacy/legacy_spec.rb
```

```console
$ gate start step 'parts/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: parts/**）
規則が多いので、数だけ出す（見るには: gate rules <部品のフォルダ>）
  parts/big/spec.md  30
  parts/clock/spec.md  2
  parts/old/spec.md  2
$ gate rules parts/clock
仕様 parts/clock/spec.md
  規則1
  規則2
```

## start の時点でコミットしていない変更があると、gate は、持ち込みとして対象から外す

```console
$ echo memo > doc/readme.txt
$ echo memo > memo.txt
$ git add doc/readme.txt
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
持ち込み（対象外）: doc/readme.txt, memo.txt
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-only --format=
app/a.txt
$ git status --short
M  doc/readme.txt
?? memo.txt
```

## 範囲の中だけを触ったとき、gate は、check を通して差分を表示する

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ echo new > app/new.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
未追跡: app/new.txt
通った。ユーザーに差分を見せて ok をもらう
```

## 仕様を直したとき、gate は、check で、消えた行と足された行を、差分の最初に出す

```console
$ gate start step 'parts/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: parts/**）
仕様 parts/clock/spec.md
  規則1
  規則2
仕様 parts/old/spec.md
  規則1
  規則2
$ echo '## 規則3' >> parts/clock/spec.md
$ printf '# 部品\n\n## 規則1\n\n```console\n$ run 1\n```\n' > parts/old/spec.md
$ gate check
仕様の変更 parts/clock/spec.md
+## 規則3
仕様の変更 parts/old/spec.md
-## 規則2
-```console
-$ run 2
-```
 parts/clock/spec.md | 1 +
 parts/old/spec.md   | 6 ------
 2 files changed, 1 insertion(+), 6 deletions(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 仕様が変わっていないとき、gate は、check で、仕様の変更を出さない

```console
$ gate start step 'parts/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: parts/**）
仕様 parts/clock/spec.md
  規則1
  規則2
仕様 parts/old/spec.md
  規則1
  規則2
$ echo changed > parts/clock/clock
$ gate check
 parts/clock/clock | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## widen で範囲を広げたとき、gate は、check で、広げた範囲も差分の最初に出す

```console
$ gate start step 'parts/clock/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: parts/clock/**）
仕様 parts/clock/spec.md
  規則1
  規則2
$ gate widen 'parts/old/**'
広げた: step（範囲: parts/clock/**, parts/old/**）。前の check は無効。gate check をやり直す
仕様 parts/old/spec.md
  規則1
  規則2
$ echo '## 規則3' >> parts/clock/spec.md
$ gate check
広げた範囲: parts/old/**
仕様の変更 parts/clock/spec.md
+## 規則3
 parts/clock/spec.md | 1 +
 1 file changed, 1 insertion(+)
通った。ユーザーに差分を見せて ok をもらう
```

## 範囲の外を触ったとき、gate は、check を通さず、触ったファイルを知らせる

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ echo new > doc/new.txt
$ git rm -q doc/readme.txt
$ gate check > /dev/null
NG 範囲外: doc/new.txt, doc/readme.txt
gate: check が通らない
(exit 1)
```

## 差分が空のとき、gate は、check を通さない

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ gate check
NG 差分が空
gate: check が通らない
(exit 1)
```

## --run のコマンドが失敗したとき、gate は、check を通さず、ok でもコミットしない

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する' --run 'test -f app/a.txt' --run 'grep -q ok app/a.txt'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check > /dev/null
NG run 失敗: grep -q ok app/a.txt
gate: check が通らない
(exit 1)
$ gate ok
gate: check が通っていない（gate check をやり直す）
(exit 1)
$ git log --format=%s
first
```

## 変わったファイルが .gate の行の glob に当たるとき、gate は、check で、行の検査を走らせる

検査の表に、`app/**` に当たれば `echo app`、`bad/**` に当たれば `false` を走らせる行がある場合

```状態
コミット済み  app/a.txt
検査の表  app/** echo app
検査の表  bad/** false
```

```console
$ gate start step 'app/**' 'bad/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**, bad/**）
$ echo changed > app/a.txt
$ gate check
app
検査: echo app (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ mkdir bad
$ echo new > bad/x.txt
$ gate check > /dev/null
NG run 失敗: false
gate: check が通らない
(exit 1)
```

## 変わったファイルが .gate の行の glob に当たらないとき、gate は、check で、行の検査を走らせない

検査の表に、`doc/**` に当たれば `echo doc` を走らせる行がある場合

```状態
コミット済み  app/a.txt
検査の表  doc/** echo doc
```

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 同じ検査が重なるとき、gate は、check で、1回だけ走らせる

検査の表に、同じ `echo same` を走らせる行が2つある場合

```状態
コミット済み  app/a.txt
検査の表  app/** echo same
検査の表  app/a.txt echo same
```

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する' --run 'echo same'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check
same
検査: echo same (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## .gate の # で始まる行と空行を、gate は、検査として読まない

検査の表に、コメントと空行がある場合

```状態
コミット済み  app/a.txt
検査の表  # 見出し
検査の表
検査の表  app/** echo app
```

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check
app
検査: echo app (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## .gate が無いとき、gate は、check で、--run の検査だけを走らせる

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する' --run 'echo run'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check
run
検査: echo run (<秒>秒)
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 範囲のファイルに秘密情報があるとき、gate は、check を通さず、値は出さずに場所を知らせる

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ secret-sample > app/a.txt
$ secret-sample > app/new.txt
$ gate check > /dev/null
NG 秘密情報: app/a.txt:1（github-pat）
NG 秘密情報: app/new.txt:1（github-pat）
gate: check が通らない
(exit 1)
```

## 秘密情報を調べられないとき、gate は、check を通さず、調べられなかったと知らせる

秘密情報を調べる gitleaks が失敗する場合

```状態
コミット済み  app/a.txt
コミット済み  app/b.txt
コミット済み  app/c.txt
コミット済み  doc/readme.txt
コミット済み  parts/clock/clock
コミット済み  parts/clock/spec.md
コミット済み  parts/old/spec.md
コミット済み  parts/legacy/legacy_spec.rb
故障  gitleaks
```

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check > /dev/null
NG 秘密情報を調べられなかった: gitleaks が失敗したので、秘匿情報は調べなかった（broken）
gate: check が通らない
(exit 1)
```

## 範囲のファイルにコメントが足されたとき、gate は、check を通さず、ファイルと行を知らせる

`git add -N` した新しいファイルも、足された行を調べる場合

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ printf 'x = 1\n# 説明\n' > app/new.rb
$ git add -N app/new.rb
$ gate check > /dev/null
NG コメント: app/new.rb:2（# 説明）
gate: check が通らない
(exit 1)
$ gate ok
gate: check が通っていない（gate check をやり直す）
(exit 1)
```

## 範囲の中の既存のファイルにコメントが足されたとき、gate は、足された行だけを知らせる

```console
$ printf '# 前から\nx = 1\n' > app/a.rb
$ git add app/a.rb
$ git commit -q -m 前準備
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ printf '# 前から\nx = 1\n  # 足した\n' > app/a.rb
$ gate check > /dev/null
NG コメント: app/a.rb:3（# 足した）
gate: check が通らない
(exit 1)
```

## 「理由: 」か「例: 」のコメント、shebang、道具への指示だけが足されたとき、gate は、check を通す

「理由: 」と「例: 」は guardrails/comment の hook が1回確かめるので、gate は止めない場合

```console
$ printf 'x=1\n' > app/tool.sh
$ git add app/tool.sh
$ git commit -q -m 前準備
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ printf '#!/bin/sh\n# 理由: Safari は 100vh にツールバーを含める\n# 例: ~/work/toypo-api\n# shellcheck disable=SC2086\nx=1\n' > app/tool.sh
$ gate check
 app/tool.sh | 4 ++++
 1 file changed, 4 insertions(+)
通った。ユーザーに差分を見せて ok をもらう
```

## コメントのあるファイルを移すか名前を変えたとき、gate は、check を通す

```console
$ printf '# 前から\nx = 1\n' > app/old.rb
$ git add app/old.rb
$ git commit -q -m 前準備
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ mv app/old.rb app/renamed.rb
$ gate check > /dev/null
$ echo $?
0
```

## 字下げだけを変えたとき、gate は、check を通す

```console
$ printf '# 前から\nx = 1\n' > app/a.rb
$ git add app/a.rb
$ git commit -q -m 前準備
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ printf 'if y\n  # 前から\n  x = 1\nend\n' > app/a.rb
$ gate check > /dev/null
$ echo $?
0
```

## 持ち込みのファイルにコメントがあるとき、gate は、check で、コメントを見ない

```console
$ printf '# 持ち込み\n' > app/carried.rb
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
持ち込み（対象外）: app/carried.rb
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
```

## 持ち込みのファイルを触ったとき、gate は、check も ok も止める

```console
$ echo memo > doc/readme.txt
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
持ち込み（対象外）: doc/readme.txt
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ echo more >> doc/readme.txt
$ gate ok
gate: 持ち込みのファイルを触っている: doc/readme.txt
(exit 1)
$ gate check > /dev/null
NG 持ち込みのファイルを触っている: doc/readme.txt
gate: check が通らない
(exit 1)
```

## start の後にコミットが増えたとき、gate は、check を通さず、ok でもコミットしない

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ echo other > doc/readme.txt
$ git commit -q -m 割り込み doc/readme.txt
$ gate ok
gate: HEAD が進んでいる
(exit 1)
$ gate check > /dev/null
NG HEAD が進んでいる（start 時 <hash>、今 <hash>）
gate: check が通らない
(exit 1)
```

## check で見せた差分のままのとき、gate は、ok で範囲のファイルを start のメッセージでコミットする

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git status --short
$ gate check
gate: gate が開いていない（gate start）
(exit 1)
```

## check のあとに差分が変わったとき、gate は、ok でコミットしない

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ echo changed again > app/a.txt
$ gate ok
gate: 見せた差分と今の差分が違う（gate check をやり直す）
(exit 1)
$ git log --format=%s
first
```

## check をしていないとき、gate は、ok でコミットしない

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate ok
gate: check が通っていない（gate check をやり直す）
(exit 1)
```

## 範囲の中のファイルを削除や移動したとき、gate は、見せた差分のままコミットする

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ rm app/a.txt
$ git rm -q app/b.txt
$ git mv app/c.txt app/d.txt
$ gate check
 app/a.txt            | 1 -
 app/b.txt            | 1 -
 app/{c.txt => d.txt} | 0
 3 files changed, 2 deletions(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-status --format=
D	app/a.txt
D	app/b.txt
R100	app/c.txt	app/d.txt
$ git status --short
```

## 範囲の中のフォルダを移して元の場所にリンクを置いたとき、gate は、見せた差分のままコミットする

```console
$ gate start step doc 'doc/**' 'shared/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: doc, doc/**, shared/**）
$ mkdir shared
$ git mv doc shared/doc
$ ln -s shared/doc doc
$ gate check
 {doc => shared/doc}/readme.txt | 0
 1 file changed, 0 insertions(+), 0 deletions(-)
未追跡: doc
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-status --format=
A	doc
R100	doc/readme.txt	shared/doc/readme.txt
$ git status --short
```

git mv でなく mv で移した場合

```console
$ gate start step doc 'doc/**' 'shared/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: doc, doc/**, shared/**）
$ mkdir shared
$ mv doc shared/doc
$ ln -s shared/doc doc
$ gate check
 doc/readme.txt | 1 -
 1 file changed, 1 deletion(-)
未追跡: doc, shared/doc/readme.txt
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-status --format=
A	doc
R100	doc/readme.txt	shared/doc/readme.txt
$ git status --short
```

## 範囲の中のリンクをフォルダに置き換えたとき、gate は、見せた差分のままコミットする

```console
$ ln -s doc app/link
$ git add app/link
$ git commit -q -m link
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ rm app/link
$ mkdir app/link
$ echo new > app/link/new.txt
$ gate check
 app/link | 1 -
 1 file changed, 1 deletion(-)
未追跡: app/link/new.txt
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-status --format=
D	app/link
A	app/link/new.txt
$ git status --short
```

## check のあとにリンクの指す先が変わったとき、gate は、ok でコミットしない

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ ln -s ../doc app/link
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
未追跡: app/link
通った。ユーザーに差分を見せて ok をもらう
$ ln -sfn ../parts app/link
$ gate ok
gate: 見せた差分と今の差分が違う（gate check をやり直す）
(exit 1)
```

## widen で glob を足すと、gate は、足した所の変更も範囲に入れて、コミットできるようにする

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ echo changed > doc/readme.txt
$ gate check > /dev/null
NG 範囲外: doc/readme.txt
gate: check が通らない
(exit 1)
$ gate widen 'doc/**'
広げた: step（範囲: app/**, doc/**）。前の check は無効。gate check をやり直す
$ gate check
広げた範囲: doc/**
 app/a.txt      | 2 +-
 doc/readme.txt | 2 +-
 2 files changed, 2 insertions(+), 2 deletions(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-only --format=
app/a.txt
doc/readme.txt
```

## widen で範囲を足すと、gate は、足した範囲に入る部品の規則も出す

```console
$ gate start step 'parts/clock/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: parts/clock/**）
仕様 parts/clock/spec.md
  規則1
  規則2
$ gate widen 'parts/old/**'
広げた: step（範囲: parts/clock/**, parts/old/**）。前の check は無効。gate check をやり直す
仕様 parts/old/spec.md
  規則1
  規則2
```

## widen のあと、gate は、前の check を無効にして、check をやり直させる

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate check
 app/a.txt | 2 +-
 1 file changed, 1 insertion(+), 1 deletion(-)
通った。ユーザーに差分を見せて ok をもらう
$ gate widen 'doc/**'
広げた: step（範囲: app/**, doc/**）。前の check は無効。gate check をやり直す
$ gate ok
gate: check が通っていない（gate check をやり直す）
(exit 1)
```

## widen の glob に持ち込みがあるとき、gate は、混ぜずに対象外のまま知らせる

```console
$ echo memo > doc/readme.txt
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
持ち込み（対象外）: doc/readme.txt
$ gate widen 'doc/**'
広げた: step（範囲: app/**, doc/**）。前の check は無効。gate check をやり直す
持ち込み（対象外のまま）: doc/readme.txt
$ echo changed > app/a.txt
$ gate check > /dev/null
$ gate ok
コミットした: <hash> fix: 入力を検証する
$ git show --name-only --format=
app/a.txt
$ git status --short
 M doc/readme.txt
```

## widen のあとも、gate は、前の範囲と --run を変えずに使う

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する' --run 'grep -q ok app/a.txt'
開いた: step（範囲: app/**）
$ gate widen 'doc/**'
広げた: step（範囲: app/**, doc/**）。前の check は無効。gate check をやり直す
$ echo changed > app/a.txt
$ echo new > other.txt
$ gate check > /dev/null
NG 範囲外: other.txt
NG run 失敗: grep -q ok app/a.txt
gate: check が通らない
(exit 1)
```

## abort すると、gate は、記録を捨て、作業フォルダの変更を残す

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ echo changed > app/a.txt
$ gate abort
閉じた
$ git status --short
 M app/a.txt
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
持ち込み（対象外）: app/a.txt
```

## まとまりを開いている間、gate は、もう1つの start を断る

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ gate start other 'doc/**' --msg 'docs: 直す'
gate: すでに「step」が開いている。gate ok か gate abort で閉じる
(exit 1)
```

## start と widen に必要な指定が足りないとき、gate は、何もせず理由を言う

```console
$ gate start step --msg 'fix: 入力を検証する'
gate: 範囲の glob が無い
(exit 1)
$ gate start step 'app/**'
gate: --msg が無い
(exit 1)
$ gate start
gate: usage: gate start <名前> <glob>... --msg <メッセージ>
(exit 1)
$ gate widen
gate: 足す glob が無い
(exit 1)
```

## まとまりを開いていないとき、gate は、widen・check・ok を断る

```console
$ gate widen 'doc/**'
gate: gate が開いていない（gate start）
(exit 1)
$ gate check
gate: gate が開いていない（gate start）
(exit 1)
$ gate ok
gate: gate が開いていない（gate start）
(exit 1)
```

## 範囲の中のパスを covers に渡すと、gate は、まだ無いファイルでも絶対パスでも相対パスでも、何も出さず成功で終わる

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ gate covers app/a.txt
$ gate covers app/deep/new.txt
$ gate covers "$PWD/app/a.txt"
$ cd app && gate covers a.txt
```

## 範囲の外のパスを covers に渡すと、gate は、何も出さず終了コード 1 で終わる

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ gate covers doc/readme.txt
(exit 1)
$ gate covers "$PWD/doc/new.txt"
(exit 1)
$ gate covers /etc/hosts
(exit 1)
```

## widen で広げた範囲のパスを covers に渡すと、gate は、成功で終わる

```console
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ gate covers doc/readme.txt
(exit 1)
$ gate widen 'doc/**'
広げた: step（範囲: app/**, doc/**）。前の check は無効。gate check をやり直す
$ gate covers doc/readme.txt
```

## まとまりを開いていないときや、パスの渡し方が違うとき、gate は、covers で、理由を1行出して終了コード 2 で終わる

```console
$ gate covers app/a.txt
gate: gate が開いていない（gate start）
(exit 2)
$ gate start step 'app/**' --msg 'fix: 入力を検証する'
開いた: step（範囲: app/**）
$ gate covers
gate: usage: gate covers <パス>
(exit 2)
$ gate covers app/a.txt app/b.txt
gate: usage: gate covers <パス>
(exit 2)
```
