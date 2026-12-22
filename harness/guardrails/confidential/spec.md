# confidential

Claude Code が `git commit` と `git push` を実行する直前に、confidential が、コミットに入る差分と、push で送るコミットを調べる。
調べるのは、鍵（トークンなどの秘匿情報）と、社外秘の語。鍵は gitleaks に任せ、社外秘の語は、リポジトリが公開のときだけ調べる。
見つけたら、命令を止めて、ファイル・行・種類だけを Claude に返す。鍵の値は返さない。
調べる部分は `scan` という命令になっていて、自分でも打てる。見つけた物は、1行1件の JSON で出る。

例の読み方: 「止まる」の行は実行されない命令、「通る」の行はそのまま実行される命令、「知らせて通る」の行は、調べなかった理由を出して実行される命令。
「理由」の行は、直前の行で Claude に返る文。`$` の行は打った命令で、続く行が画面に出た物、`(exit 1)` は終了コード。
状態の `（鍵）` は、鍵に見える偽の文字列。内容の `\n` は改行。
画面に出る `/work` は、検査用に作った一時フォルダの場所の印、`（コミット）` はコミットの ID の印。
2行以上の命令は、2行目からを8文字下げて書く。

状態に書かない所は、リポジトリ `repo` の中で打つ・リポジトリは非公開・社内の語は「社内コード名ゼウス」だけ、となっている。

## ステージした差分に鍵があると、confidential は、git commit を止める

```状態
ステージ  config.rb  # 設定\nTOKEN = "（鍵）"
```

```hook
止まる  git commit -m x
理由    config.rb:2（github-pat）
```

## ステージした差分に鍵が無いと、confidential は、git commit を止めない

```状態
ステージ  a.rb  x = 1
```

```hook
通る    git commit -m x
```

## git commit -a を打つと、confidential は、ステージしていない追跡ファイルの変更も調べる

```状態
コミット  config.rb  TOKEN = nil
作業ツリー  config.rb  TOKEN = "（鍵）"
```

```hook
止まる  git commit -am x
理由    config.rb:1
通る    git commit -m x
```

## git commit の前に別の語や記号があっても、confidential は、ステージした差分を調べる

```状態
ステージ  config.rb  TOKEN = "（鍵）"
```

```hook
止まる  ls ; git commit -m x
止まる  GIT_AUTHOR_NAME=x git commit -m x
止まる  (git commit -m x)
止まる  ls # don't
        git commit -m x
止まる  cat <<EOF > memo.md
        notes
        EOF
        git commit -m x
止まる  git commit -m 'it
```

## 別のフォルダから git -C や cd で打っても、confidential は、打つ先のリポジトリを調べる

```状態
ステージ  config.rb  TOKEN = "（鍵）"
作業場所  repo の外
```

```hook
止まる  git -C repo commit -m x
止まる  cd repo && git add . && git commit -m x
```

## 同じ指摘を続けて受けたとき、confidential は、2回目から止めない

```状態
ステージ  config.rb  TOKEN = "（鍵）"
```

```hook
止まる  git commit -m x
通る    git commit -m x
```

## git push を打つと、confidential は、上流との差にあるコミットの鍵を調べる

```状態
上流  あり
コミット  config.rb  TOKEN = "（鍵）"
```

```hook
止まる  git push
理由    config.rb:1
```

送る物が無い場合

```状態
上流  あり
```

```hook
通る    git push
```

## 上流が無いまま git push を打つと、confidential は、main との差にあるコミットの鍵を調べる

```状態
コミット  README.md  clean
ブランチ  topic
コミット  config.rb  TOKEN = "（鍵）"
```

```hook
止まる  git push -u origin topic
理由    config.rb:1
```

## ステージした鍵に scan staged を打つと、confidential は、ファイル・行・種類だけを返す

```状態
ステージ  config.rb  # 設定\nTOKEN = "（鍵）"
```

```console
$ scan staged
{"kind":"secret","key":"secret\tconfig.rb:github-pat:2","text":"config.rb:2（github-pat）"}
(exit 1)
```

鍵が無い場合

```状態
ステージ  a.rb  x = 1
```

```console
$ scan staged
```

## scan に範囲を渡すと、confidential は、渡された範囲の鍵だけを見つける

```状態
コミット  config.rb  TOKEN = nil
コミット  old.rb  TOKEN = "（鍵）"
作業ツリー  config.rb  TOKEN = "（鍵）"
作業ツリー  new.rb  TOKEN = "（鍵）"
```

```console
$ scan tracked
{"kind":"secret","key":"secret\t/work/repo/config.rb:github-pat:1","text":"config.rb:1（github-pat）"}
(exit 1)
$ scan range HEAD~1..HEAD
{"kind":"secret","key":"secret\t（コミット）:old.rb:github-pat:1","text":"old.rb:1（github-pat）"}
(exit 1)
$ scan range HEAD..HEAD
$ scan files new.rb
{"kind":"secret","key":"secret\t/work/repo/new.rb:github-pat:1","text":"new.rb:1（github-pat）"}
(exit 1)
$ scan files
$ scan files gone.rb
```

## 公開リポジトリでは、confidential は、社内の語を行まで示して止める

```状態
公開  PUBLIC
ステージ  doc.md  概要\n社内コード名ゼウスの設計
```

```hook
止まる  git commit -m x
理由    doc.md:2
```

```console
$ scan staged
{"kind":"word","key":"word\tdoc.md\t2\t社内コード名ゼウス","text":"doc.md:2 (internal word /社内コード名ゼウス/)"}
(exit 1)
$ scan files doc.md
{"kind":"word","key":"word\tdoc.md\t2\t社内コード名ゼウス","text":"doc.md:2 (internal word /社内コード名ゼウス/)"}
(exit 1)
```

## 非公開リポジトリでは、confidential は、社内の語を調べない

```状態
ステージ  doc.md  概要\n社内コード名ゼウスの設計
```

```hook
通る    git commit -m x
```

```console
$ scan staged
```

## 公開かどうかを1度調べたあと、confidential は、短い間は調べ直さない

```状態
公開  PUBLIC（1回だけ答える）
ステージ  doc.md  概要\n社内コード名ゼウスの設計
```

```hook
止まる  git commit -m x
止まる  git commit -m y
```

## 公開かどうか分からないとき、confidential は、社内の語を調べずに、知らせて通す

```状態
公開  不明
ステージ  doc.md  概要\n社内コード名ゼウスの設計
```

```hook
知らせて通る  git commit -m x
理由    cannot tell whether the repository is public
```

```console
$ scan staged
cannot tell whether the repository is public, so internal words were not checked
```

## 社内の語の一覧が無いと、confidential は、公開かどうかを調べない

```状態
公開  不明
社内の語  （無い）
ステージ  doc.md  概要\n社内コード名ゼウスの設計
```

```hook
通る    git commit -m x
```

## gitleaks が使えないとき、confidential は、鍵を調べなかった理由を出して、止めない

```状態
gitleaks  無い
ステージ  config.rb  TOKEN = "（鍵）"
```

```hook
知らせて通る  git commit -m x
理由    gitleaks is not installed
```

```console
$ scan staged
gitleaks is not installed, so secrets were not checked (mise use -g gitleaks)
(exit 2)
```

gitleaks が失敗する場合

```状態
gitleaks  失敗する
ステージ  a.rb  x = 1
```

```console
$ scan staged
gitleaks が失敗したので、秘匿情報は調べなかった（）
(exit 2)
```

## git commit と git push 以外の命令なら、confidential は、何も調べない

```状態
ステージ  config.rb  TOKEN = "（鍵）"
```

```hook
通る    git status
通る    ls -la
通る    echo "run git commit after ok"
通る    echo 'git commit' > /dev/null
通る    cat <<'EOF' > memo.md
        next: git commit -m x
        git commit -m y
        EOF
```

## git のリポジトリの外では、confidential は、何も調べない

```状態
ステージ  config.rb  TOKEN = "（鍵）"
作業場所  git ではないフォルダ
```

```hook
通る    git commit -m x
```

```console
$ scan staged
scan: outside a git repository
(exit 3)
```

## scan の使い方を間違えると、confidential は、使い方を出して終わる

```console
$ scan range
scan: usage: scan staged|tracked|range <範囲>|files [<ファイル>...] (scan --help)
(exit 64)
$ scan staged extra
scan: usage: scan staged|tracked|range <範囲>|files [<ファイル>...] (scan --help)
(exit 64)
$ scan bogus
scan: usage: scan staged|tracked|range <範囲>|files [<ファイル>...] (scan --help)
(exit 64)
```

## 使い方を聞かれると、confidential は、1行目に何をする命令かを出す

```console
$ scan --help | head -1
scan - guardrails/confidential の判定。git の差分やファイルに、秘匿情報と社外秘が入っていないか調べる（git のリポジトリの中で打つ）
$ hook confidential --help | head -1
hook - guardrails/confidential の Claude Code PreToolUse hook（Bash）。git commit・git push の前に、confidential/scan で秘匿情報と社外秘を調べて止める。
```
