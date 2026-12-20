# 返却期限までの残り日数を出す

## 目的
利用者や職員が、貸出の返却期限まであと何日かを確かめられるようにする。

## 範囲
- lib/loan.rb
- test/loan_test.rb

## 仕様
- Loan#days_left(today) は、期限の日までの残り日数を整数で返す。期限の日当日は0
- 期限を過ぎていれば、過ぎた日数を負の数で返す
- 返却済みの貸出は nil を返す

## 設計方針
- 期限は Loan#due_on を使い、日数は Date の差から求める
- 先に読む物: lib/loan.rb の due_on と overdue?
