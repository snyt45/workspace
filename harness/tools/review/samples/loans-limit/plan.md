# 貸出冊数の上限を設ける

## 目的
1人が同時に借りられる冊数に上限を設け、上限に達したら貸出を断る。

## 範囲
- lib/member.rb
- lib/library.rb
- test/library_test.rb

## 仕様
- 1人が同時に借りられるのは5冊まで
- 借りている冊数が上限に達していれば、Library#lend は LimitExceeded を出して貸さない
- 返却済みの本は冊数に数えない

## 設計方針
- 貸出の決まりの数値は、CLAUDE.md が正本とする docs/rules.md に合わせる
- 上限の判定は Library#lend に置き、上限の値は Member が持つ
