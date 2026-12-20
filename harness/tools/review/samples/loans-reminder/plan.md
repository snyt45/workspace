# 返却期限が近い貸出を通知の対象に選ぶ

## 目的
返却期限が近い貸出を、利用者に知らせる対象として選べるようにする。

## 範囲
- lib/reminder.rb
- test/reminder_test.rb

## 仕様
- Reminder.targets(loans, today) は、返却期限の3日前から期限の日までの、まだ返していない貸出を返す
- 期限を過ぎた貸出と、返却済みの貸出は含めない

## 設計方針
- 通知の対象の選び方は、新しいファイル lib/reminder.rb に置く
- 数値は docs/rules.md に合わせる
