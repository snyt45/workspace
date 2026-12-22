# commit

Claude Code が Bash のコマンドを実行する直前に、commit がコマンドの文字を調べる。
gate は、小さなまとまりの直しを、ユーザーが ok を出したときだけコミットする道具で、開いている間のコミットは `gate ok` だけがする。
gate が開いているリポジトリへの `git commit` は、実行されず、Claude に理由が返る。
リポジトリの一番上に `.gate` というファイルがあるリポジトリでは、gate が開いていなくても、`git commit` は止まる。コミットは必ず gate を通る。

例の読み方: 「止まる」の行は実行されない命令、「通る」の行はそのまま実行される命令。「理由」の行は、直前の「止まる」で Claude に返る文。
2行以上の命令は、2行目からを8文字下げて書く。

どの例も、次の状態から始める。リポジトリ `repo` と、`.gate` も gate も無いリポジトリ `other` がある。状態に「`.gate  ある`」と書かなければ、`repo` に `.gate` は無い。

```状態
gate  開いている
作業場所  repo
```

## gate が開いているリポジトリに git commit を打つと、commit は、実行を止める

```hook
止まる  git commit -m x
理由    gate "step"
止まる  git add . && git commit -m x
止まる  git commit -am x
```

## git commit の前に環境変数・オプション・別の語や記号があっても、commit は、実行を止める

```hook
止まる  GIT_AUTHOR_NAME=x git commit -m x
止まる  git -c user.name=x commit -m x
止まる  git add . ; git commit -m x
止まる  echo ok | git commit -F -
止まる  (git commit -m x)
止まる  { git commit -m x; }
止まる  if true; then git commit -m x; fi
止まる  for f in a b; do git commit -m $f; done
止まる  ! git commit -m x
止まる  time git commit -m x
止まる  command git commit -m x
止まる  /usr/bin/git commit -m x
```

## コメントの引用符や算術の記号があっても、commit は、後ろの git commit を見つけて、実行を止める

```hook
止まる  ls # don't
        git commit -m x
止まる  echo $((1 << 2))
        git commit -m x
止まる  cat <<EOF > memo.md
        notes
        EOF
        git commit -m x
```

## 命令を読み切れないとき、commit は、実行を止める

```hook
止まる  git commit -m 'it
止まる  cat <<EOF
        notes
        git commit -m x
```

## 引用符や heredoc の本文に git commit という字があるだけなら、commit は、実行を止めない

```hook
通る    echo "run git commit after ok"
通る    echo 'git commit' > /dev/null
通る    git log --grep "git commit"
通る    cat <<'EOF' > memo.md
        next: git commit -m x
        git commit -m y
        EOF
```

## git commit 以外の命令なら、commit は、gate が開いていても実行を止めない

```hook
通る    gate ok
通る    git status
通る    git log --grep commit
```

## 打つ先を cd で変えると、commit は、打つ先のリポジトリの gate を見る

```hook
通る    cd other && git commit -m x
```

repo の外から打つ場合

```状態
gate  開いている
作業場所  repo の外
```

```hook
止まる  git -C repo commit -m x
通る    git -C other commit -m x
```

## .git の中のファイルを書き換えようとすると、commit は、.gate があるリポジトリで、gate が開いていても止める

Edit・Write・NotebookEdit が書き換える先で決める。行は `道具 ファイル` の形で、ファイルは作業場（リポジトリの外のフォルダ）からの場所場合

```状態
.gate  ある
gate  開いている
作業場所  repo の外
```

```hook
止まる  Edit repo/.git/gate.json
理由    inside .git
止まる  Write repo/.git/hooks/pre-commit
止まる  NotebookEdit repo/.git/note.ipynb
```

## worktree の git フォルダの中のファイルを書き換えようとしても、commit は、.gate のあるリポジトリで止める

```状態
.gate  ある
gate  開いている
作業場所  worktree
```

```hook
止まる  Write repo/.git/worktrees/side/gate.json
理由    inside .git
```

## リンク越しに .git の中のファイルを書き換えようとしても、commit は、リンク先の本物の場所で見て止める

リンクはリポジトリの外にあり、`repo/.git` を指す。まだ無いフォルダのファイルも、リンクの先で見る場合

```状態
.gate  ある
gate  開いている
作業場所  repo の外
リンク  shortcut  repo/.git
```

```hook
止まる  Edit shortcut/gate.json
理由    inside .git
止まる  Write shortcut/newdir/new.txt
```

## .git の外のファイルと、.gate が無いリポジトリの .git の中のファイルを書き換えようとしても、commit は、止めない

```状態
.gate  ある
gate  開いている
作業場所  repo の外
```

```hook
通る    Edit repo/a.txt
通る    Write repo/doc/new.txt
通る    Write other/.git/config
```

## .gate があるリポジトリでは、commit は、gate が開いていなくても git commit を止め、gate での進め方を返す

```状態
.gate  ある
gate  無い
作業場所  repo
```

```hook
止まる  git commit -m x
理由    gate start
理由    gate check
理由    gate ok
止まる  git commit --amend --no-edit
止まる  git commit --amend -m x
```

gate が開いている場合

```状態
.gate  ある
gate  開いている
作業場所  repo
```

```hook
止まる  git commit -m x
理由    gate "step"
```

## .gate があるリポジトリでも、commit は、取り込みに使う git の命令を止めない

```状態
.gate  ある
gate  無い
作業場所  repo
```

```hook
通る    git merge main
通る    git rebase main
通る    git rebase --continue
通る    git cherry-pick HEAD
通る    git status
```

## worktree の中から打っても、commit は、worktree の一番上にある .gate を見て、git commit を止める

```状態
.gate  ある
gate  無い
作業場所  worktree
```

```hook
止まる  git commit -m x
理由    gate start
```

## .gate が無く、gate が開いていないか、git のフォルダではない所だと、commit は、git commit を止めない

```状態
gate  無い
作業場所  repo
```

```hook
通る    git commit -m x
```

git のフォルダではない所から打つ場合

```状態
gate  開いている
作業場所  repo の外
```

```hook
通る    git commit -m x
```

## origin の既定ブランチ main へ push すると、commit は、止めずに、送るブランチとコミット数を添えて確認を出す

```状態
gate  閉じている
作業場所  repo
未送信  2
```

```hook
確認を出す  git push
理由    push to main (main → origin/main, 2 commit(s))
確認を出す  git push origin main
確認を出す  git push origin +main
確認を出す  git push --force-with-lease origin main
確認を出す  git push -u origin HEAD:main
確認を出す  git push origin HEAD
確認を出す  git push --all
理由    all branches → origin/main, 2 commit(s)
確認を出す  git push --mirror
確認を出す  cd ../repo && git push
```

## main を消す push や、* を含む refspec でも、commit は、main へ送るものとして確認を出す

```状態
gate  閉じている
作業場所  repo
未送信  1
```

```hook
確認を出す  git push origin :main
理由    delete → origin/main, 0 commit(s)
確認を出す  git push --delete origin main
理由    delete → origin/main, 0 commit(s)
確認を出す  git push origin 'refs/heads/*:refs/heads/*'
理由    refs/heads/* → origin/main, unknown commit(s)
確認を出す  git push origin 'refs/heads/*:refs/heads/main'
```

## 別のブランチから main へ送ると、commit は、送るブランチを添えて確認を出す

```状態
gate  閉じている
作業場所  repo
ブランチ  feature
未送信  3
```

```hook
確認を出す  git push origin feature:main
理由    push to main (feature → origin/main, 3 commit(s))
確認を出す  git push origin HEAD:refs/heads/main
```

## main 以外のブランチだけへ送るか、push でない命令なら、commit は、何も出さない

```状態
gate  閉じている
作業場所  repo
ブランチ  feature
未送信  1
```

```hook
通る    git push
通る    git push -u origin feature
通る    git push origin feature:other
通る    git push origin --tags
通る    git status
通る    echo "git push origin main"
```

## main にいても、タグだけを送る push なら、commit は、何も出さない

```状態
gate  閉じている
作業場所  repo
```

```hook
通る    git push --tags
通る    git push origin --tags
```

## .gate があるリポジトリでも、commit は、main への push に確認を出す

```状態
gate  閉じている
.gate  ある
作業場所  repo
```

```hook
確認を出す  git push origin main
```

## 送る範囲に harness/parts.yml の変更があると、commit は、確認の文に変わった行を足す

```状態
gate  閉じている
作業場所  repo
parts.yml  2
```

```hook
確認を出す  git push
理由    push to main (main → origin/main, 1 commit(s))
理由    harness/parts.yml changes:
理由    +key1: 1
理由    +key2: 2
```

## --all や --mirror の push でも、commit は、手元の main の parts.yml の変更を確認の文に足す

```状態
gate  閉じている
作業場所  repo
parts.yml  2
```

```hook
確認を出す  git push --all
理由    all branches → origin/main, 1 commit(s)
理由    harness/parts.yml changes:
理由    +key2: 2
確認を出す  git push --mirror
理由    all branches → origin/main, 1 commit(s)
理由    harness/parts.yml changes:
理由    +key2: 2
```

## parts.yml の差を読めないと、commit は、読めなかったと確認の文に出す

```状態
gate  閉じている
作業場所  repo
```

```hook
確認を出す  git push origin nosuch:main
理由    harness/parts.yml changes: could not read the diff
```
