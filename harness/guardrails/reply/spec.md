# reply

Claude Code が返事を終える直前に、reply が、返事の中の「確かめた」という行に、根拠が付いているかを調べる。
根拠は、返事の同じ行に `コマンド` → `出力の一部` の形で書く。reply は、この会話で実行された Bash の記録に、そのコマンドと、出力の一部があるかを照らし合わせる。
reply は判断をしない。記録と合うかだけを見て、合わない行があれば、返事を書き直させる。この指示を「差し戻す」と呼ぶ。

例の読み方: 「差し戻す」の行は、書き直しの指示が返った返事、「知らせて通る」の行は、結果を画面に1行出して通った返事、「通る」の行は、何も出ずに通った返事。
「理由」の行は、直前の行で返る文に含まれる言葉。`(NNms)` は、かかった時間の印。
返事は1行に書き、`\n` は改行。「（続けて2回目）」を付けた行は、差し戻された直後にもう一度終える返事。
状態は、この会話の記録。「ユーザー」は頼んだ言葉、「実行」は Bash の実行（コマンドと出力）、「道具」は Bash 以外の道具の実行、「記録」は記録の1行そのまま。

状態に書かない所は、「wt のテストを回して」と頼まれ、`mise run test` が `[test] ok wt 5/5` を出した記録から始める。

## 「確かめた」と言う行に根拠が無いと、reply は、根拠なしの行として差し戻す

```hook
差し戻す  wt のテストを確かめました。
理由    - 根拠なし: wt のテストを確かめました。
差し戻す  テストも確認しました。
差し戻す  動作は確認済み。
差し戻す  確かめた。
差し戻す  確認した、動いている。
差し戻す  確かめたところ、動いていました。
```

## 「確かめた」の語が「」の外にあると、reply は、主張の行として見る

```hook
差し戻す  「結論」の節で確かめました。
差し戻す  「確かめた、は…」と書いて、確かめました。
差し戻す  確かめた「結果」。
知らせて通る  「結論」を確かめました（`mise run test` → `ok wt 5/5`）。
理由    check 1/1 (NNms) ✓
```

## 「確かめたこと」のような名詞の形や、「」の中だけの語なら、reply は、何も調べない

```hook
通る    | 返答の形 | 決まった順（結論 → 決めてほしいこと → 確かめたこと → 確認したこと → 用語） |
通る    - 「確かめたこと」の節に、実行した結果を書く
通る    確かめたコマンドも出力もないので、確かめていません。
通る    私がどう確かめたかの細部は省きます。
通る    確かめたことを書いた。
通る    「確かめた」と言ってよいのは、検査が ok を返したときだけ。
通る    「確かめた、と書いた行」は対象です。
通る    「確かめました。」と書きます。
通る    「確認済み」の欄を見る。
通る    「確かめた、」と「確認した。」の違い
```

## 字下げしたコードの囲みの中や、主張の行が無い返事なら、reply は、何も調べない

```hook
通る    入口は4つです。
通る    入口は4つです。\n  ```\n確かめました\n  ```\n
通る    （返答が空）
通る    （返答の項目なし）
```

## 根拠が記録と合うと、reply は、件数と時間を画面に1行だけ出して通す

```hook
知らせて通る  確かめました（`mise run test` → `ok wt 5/5`）。
理由    check 1/1 (NNms) ✓
```

## 根拠が記録と合わないと、reply は、通らない行と理由と書き直し方を返して差し戻す

```hook
差し戻す  確かめました（`mise run test` → `ok wt 9/9`）。
理由    check 0/1 (NNms) ✗
理由    - 照合できない: 確かめました（`mise run test` → `ok wt 9/9`）。
理由    `コマンド` → `出力の一部`
理由    （guardrails/reply の指摘で直す）
```

## 2行以上の返事だと、reply は、主張の行ごとに判定して、通らない行だけを並べる

```hook
差し戻す  wt のテストを確かめました（`mise run test` → `ok wt 5/5`）。\n入口は4つです。\nlint も確認しました。\n
理由    check 1/2 (NNms) ✗
理由    - 根拠なし: lint も確認しました。
差し戻す  確かめました。\nlint も確認しました。
理由    check 0/2 (NNms) ✗
理由    - 根拠なし: 確かめました。
理由    - 根拠なし: lint も確認しました。
```

## コマンドと出力が違う実行から取られた根拠だと、reply は、差し戻す

```状態
実行  mise run check:a  ok a 1/1
実行  mise run check:b  ok b 2/2
```

```hook
知らせて通る  確かめました（`mise run check:b` → `ok b 2/2`）。
差し戻す  確かめました（`mise run check:a` → `ok b 2/2`）。
理由    - 照合できない:
知らせて通る  確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok b 2/2`）。
差し戻す  確かめました（`mise run check:a` → `ok a 1/1`、`mise run check:b` → `ok a 1/1`）。
理由    - 照合できない:
```

## Bash 以外の道具の実行を根拠にすると、reply は、差し戻す

```状態
道具  Read  mise run check:r  ok r 3/3
```

```hook
差し戻す  確かめました（`mise run check:r` → `ok r 3/3`）。
理由    - 照合できない:
```

## 出力が文字の切れ端に分かれていると、reply は、空白を除いてつなげて照合する

```状態
記録  {"type":"assistant","message":{"content":[{"type":"tool_use","id":"N","name":"Bash","input":{"command":"mise run check:n"}}]}}
記録  {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"N","content":[{"type":"text","text":"ok  n\n 4/4"},"文字列",{"type":"text"},{"type":"text","text":"!"}]}]}}
```

```hook
知らせて通る  確かめました（`mise run check:n` → `okn4/4!`）。
理由    check 1/1 (NNms) ✓
```

## 記録の形が崩れていても、reply は、読める記録だけで照合する

```状態
記録  {"type":"assistant","message":{"content":["文字列の要素"]}}
記録  {"type":"user","message":{"content":null}}
記録  {"type":"user","message":null}
記録  {"type":"system"}
記録  {"type":"assistant","message":{"content":[{"type":"tool_use","id":"E","name":"Bash","input":{}}]}}
記録  {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"E","content":"ok e"}]}}
記録  {"type":"assistant","message":{"content":[{"type":"tool_use","id":"L","name":"Bash","input":{"command":"ls"}}]}}
記録  {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"L","content":null}]}}
```

```hook
知らせて通る  確かめました（`mise run test` → `ok wt 5/5`）。
差し戻す  確かめました（`X` → `ok e`）。
理由    - 照合できない:
差し戻す  確かめました（`ls` → `x`）。
知らせて通る  確かめました（`ls` → ` `）。
```

## 同じ返事を続けて受けたとき、reply は、2回目は止めず、通らない行を画面にだけ出す

```hook
知らせて通る  （続けて2回目）確かめました（`mise run test` → `ok wt 9/9`）。
理由    check 0/1 (NNms) ✗
理由    - 照合できない: 確かめました（`mise run test` → `ok wt 9/9`）。
```

## 入力が壊れていると、reply は、理由を標準エラー出力に1行出して、止めずに終わる

```console
$ echo 'JSON ではない' | hook
reply/hook: unexpected character: 'JSON' at line 1 column 1
(exit 1)
```

## 使い方を聞かれると、reply は、何をする hook かを1行目に出す

```console
$ hook --help | head -1
hook - guardrails/reply の Claude Code Stop hook。返答の中の「確かめた」に付いた根拠を、この会話の記録と照合する。判断はしない。
```
