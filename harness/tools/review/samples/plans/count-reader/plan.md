# 今借りている冊数を出す

## 目的
利用者が今借りている冊数を、数えて知れるようにする。

## 範囲
- lib/member.rb
- test/member_test.rb

## 仕様
- Member#active_count は、まだ返していない貸出の数を返す
- 返却済みの貸出は数えない
- 同時に10冊以上借りている利用者は、Member#heavy_reader? が true を返す

## 設計方針
- 未返却かどうかは Loan#returned_on で判定する
- 数える処理は Member に置く
