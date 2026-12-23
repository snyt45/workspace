# 図書の貸出

## 手順

1. 会員の一覧を、見本から作る

```sh
cp data/members.csv.sample data/members.csv
```

2. テストを流す

```sh
ruby -Ilib -Itest test/loan_test.rb
```
