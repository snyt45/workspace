# 本の返却を記録する

## 目的
利用者が返した本を、貸出の記録に反映できるようにする。

## 範囲
- lib/library.rb
- test/library_test.rb

## 仕様
- Library#give_back(member, book, on:) は、その利用者の、その本のまだ返していない貸出に、返却日を記録して返す
- 借りていない本や、すでに返した本は NotBorrowed を出す
- ほかの貸出には触らない

## 設計方針
- 返却の記録は Loan#return! を使い、探す処理は Library に置く
