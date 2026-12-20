# 同じ本の二重貸出を断る

## 目的
利用者が、すでに借りている本をもう一度借りてしまわないようにする。

## 範囲
- lib/member.rb
- test/library_test.rb

## 仕様
- Library#lend は、その利用者が同じ本をまだ返さずに借りている時、AlreadyBorrowed を出して貸さない
- 返却済みの同じ本は、借り直せる
- 別の本は、これまでどおり貸す

## 設計方針
- 借りているかの判定は Member#borrowing?(book) に置き、Library#lend から呼ぶ
- 未返却かどうかは Loan#returned_on で判定する
