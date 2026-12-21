# 貸出の期限を延長する

## 目的
返し終わっていない本を、もう少し借り続けられるようにする。

## 範囲
- lib/loan.rb
- test/loan_test.rb

## 仕様
- Loan#renew!(today) は、返却期限を、今の期限の日から14日延ばす
- 延長は1回まで。2回目は Loan::AlreadyRenewed を出す
- 期限を過ぎた貸出と、返却済みの貸出は延長できない。Loan::NotRenewable を出す

## 設計方針
- 延長の判断は Loan に置く
- 数値は docs/rules.md に合わせる
