# command

Claude Code が Bash のコマンドを実行する直前に、command がコマンドの文字を調べる。
「止まる」の行は実行されず、Claude に理由が返る。「通る」の行は、そのまま実行される。
本番のクラスタ名と AWS アカウント ID は、ユーザーが production-words というファイルに1行ずつ書く。

どの例も、次の状態から始める。

```状態
production-words  example-production-cluster
```

## production-words に書かれた語をコマンドが含むと、command は、実行を止める

```hook
止まる  kubectl --context example-production-cluster get pods
通る    kubectl --context example-staging-cluster get pods
```

## production-words に語が1つも無いと、command は、すべてのコマンドの実行を止める

```状態
production-words  （ファイルが無い）
```

```hook
止まる  ls
理由    production-words
```

```状態
production-words  # 説明の行だけ
```

```hook
止まる  ls
理由    production-words
```

## クラスタやインフラを変更するコマンドだと、command は、実行を止める

```hook
止まる  kubectl config use-context foo
通る    kubectl get configmaps
止まる  kubectl apply -f app.yaml
通る    kubectl diff -f app.yaml
止まる  terraform apply -auto-approve
通る    terraform plan
止まる  ./deploy.sh --apply
通る    ./deploy.sh --dry-run
```

## アプリや開発道具をまとめて更新するコマンドだと、command は、実行を止める

```hook
止まる  brew bundle --file=Brewfile
止まる  brew upgrade gh
通る    brew list --versions
通る    brew info --cask google-japanese-ime
止まる  mise run setup
止まる  mise r packages
止まる  mise run tools
通る    mise run link
```

## rm の語がコマンドの文字にあると、command は、引用符や文章の中でも、次の区切りまでを対象として調べる

```hook
止まる  sudo /bin/rm -fr /
止まる  sh -c 'rm -rf /'
止まる  bash <<< 'rm -rf /'
止まる  echo "$(rm -rf /)"
止まる  git commit -m 'stop rm -rf / before it runs'
止まる  echo ok # memo \
        rm -rf /
止まる  >log rm -rf /
止まる  rm -rf /*>/dev/null
止まる  \rm -rf /
止まる  bash <<<'rm -rf /'
止まる  echo `rm -rf /`
止まる  rm -rf 'old (1)' /
止まる  rm -rf 'a>' /
止まる  git commit -m 'x -> rm -rf /'
止まる  rm 2>&1 -rf /
止まる  rm &>log -rf /
止まる  (cd /tmp && rm -rf *)
止まる  rm -rf "$(cat rm.log)" /
止まる  rm -rf \
        /
```

## rm の対象が、ルート、直下のフォルダ、ホームのどれかを指すと、command は、実行を止める

```hook
止まる  rm -rf /
理由    top-level folder
理由    Name the specific files or folders
止まる  rm -r /tmp/x /System
止まる  rm -rf //tmp/../
止まる  rm -rf /Users/*/*
止まる  rm -rf ~
理由    home folder
止まる  rm -rf "${HOME:?}"/*
止まる  rm -rf "${HOME:?HOME is not set}"/*
止まる  rm -rf $HOME/{*,.*}
止まる  rm -rf /Users/"$USER"/*
止まる  rm -rf /Users//${USER}
止まる  rm -rf ~/../../../../../../../..
止まる  rm -rf ~/../.SANDBOX-HOME
```

## rm の対象が、名前の無い、今の場所か上の場所の全部だと、command は、実行を止める

```hook
止まる  rm -rf *
理由    everything in a folder
止まる  rm -rf .
止まる  rm -rf ../*
止まる  rm -f .*
```

## rm の対象が、変数を空にするとルートになると、command は、実行を止める

```hook
止まる  rm -rf $DIR/
理由    variable is empty
止まる  rm -rf "$DIR"/*/
止まる  rm -rf ${DIR:-}/*
止まる  rm -rf $A$B/*
止まる  rm -rf "$ROOT/$SUB"/*
止まる  rm -rf ${DIR:-${OTHER}}/*
止まる  rm -rf "$@"/
止まる  rm -rf "$HOMEDIR/"
止まる  rm -rf "$(dirname "$(pwd)")"/*
理由    $(...)/*
止まる  rm -rf "$(rm -f log; pwd)"/*
止まる  rm -rf "$(ls | grep -v "(old)")"/*
通る    rm -rf $(pwd)build/
```

## rm に --no-preserve-root が付くと、command は、実行を止める

```hook
止まる  rm -rf --no-preserve-root /tmp/x
理由    --no-preserve-root /tmp/x
```

## find がルート、直下のフォルダ、ホームから始まり、消す指定が付くと、command は、実行を止める

```hook
止まる  find / -name '*.log' -delete
止まる  find ~ \( -name a -o -name b \) -delete
止まる  find -f /Users -exec /bin/rm -rf {} +
止まる  /usr/bin/find ~ -delete
止まる  find ~ -exec echo {} \; -delete
止まる  echo "$(find / -delete)"
通る    find / -name '*.log'
通る    find ~ -name x; rm a.txt
通る    find . -name '*.log' -delete
通る    find . -path /tmp -prune -o -delete
通る    find ~/work/app/tmp -exec rm {} \;
```

## rm の対象が特定の物か、広い対象が rm の区切りの後にあると、command は、実行を止めない

```hook
通る    rm a.txt
通る    rm -rf ./build
通る    rm -rf ~/work/app/tmp
通る    rm -rf /private/tmp/x/y
通る    rm -rf /tmp/x
通る    rm -f *.log
通る    rm -rf "$DIR/build"
通る    rm -rf "$DIR"
通る    rm -f /tmp/x 2>$TMPDIR/err.log
通る    rm a.txt > "$DIR"/out.log
通る    rm a.txt && ls .
通る    git rm a.txt; ls /
通る    echo /
```

## 止める対象のコマンドが行の途中や2行目にあっても、command は、実行を止める

```hook
止まる  true;kubectl apply -f app.yaml
止まる  echo ok|terraform apply
止まる  cd ~/.dotfiles && brew bundle
止まる  echo ok
        kubectl config view
```

## 止める対象と名前が似ているだけのコマンドだと、command は、実行を止めない

```hook
通る    kubectl-config view
通る    terraform applyx
通る    mise run setup-hooks
通る    echo x--apply
```
