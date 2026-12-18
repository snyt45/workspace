# PR の1枚を付ける

PR の説明を作った後に読む。workflow `pr` は PR に何も上げない。返った onePage を PR の Artifacts タブに付けるのは、外に見える書き込みなので、毎回ユーザーが通してから。

1. `agent-files add <onePage> "<題>"` で、出力された1行（写しの HTML のパス）を控え、ユーザーに `agent-files` で確かめてもらう。直したら md を直して足し直す（写しのパスは変わる）
2. ユーザーが通したら、写しの HTML を上げる。同じ名前が既にあれば（`gh pr-artifact list <PR>` で番号を見る）作らずに置き換える
   ```
   gh pr-artifact create <PR> <写しの HTML>#<名前> --type embedded_html
   gh pr-artifact edit <PR> <番号> -F <写しの HTML>
   ```
   名前は ASCII の英数字で始まり、英数字で終わる物にする（例: `PR overview`）。日本語の名前は弾かれる

上げられるのは、GitHub の Feature Preview で Pull Request Artifacts を有効にしている時だけ。
