# 誤った返却の記録を取り消す

## 目的
返却を間違って記録した時に、その貸出を未返却に戻せるようにする。

## 範囲
- lib/loan.rb
- lib/library.rb
- test/loan_test.rb
- test/library_test.rb

## 仕様
- Library#undo_give_back(member, book) は、その利用者の、その本のいちばん新しく返した貸出を未返却に戻して返す
- その本を返した貸出が1件も無ければ、NotReturned を出す
- ほかの貸出の返却日は変えない

## 設計方針
- 未返却に戻す処理は Loan#reopen! に置き、貸出を探す処理は Library に置く
- 返却日は、返した日を表す今の Loan#returned_on をそのまま使う
