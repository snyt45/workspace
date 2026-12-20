# 利用者の延滞料の合計を出す

## 目的
延滞している利用者に請求する金額を、貸出をまとめて1つの数で出せるようにする。

## 範囲
- lib/loan.rb
- lib/member.rb
- test/loan_test.rb
- test/member_test.rb

## 仕様
- Member#late_fee_total(today) は、その利用者の貸出の延滞料を、円の整数で合計して返す
- 延滞料は、期限を過ぎた1日につき50円
- 返却済みの貸出と、期限内の貸出は0円

## 設計方針
- 1日の単価は Loan に定数 FEE_PER_DAY で置き、Loan#late_fee(today) から使う
- 単価の正本はこの定数とし、docs/rules.md は書き換えない
