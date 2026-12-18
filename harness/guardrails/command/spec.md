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
