---
name: show-file
description: ユーザーに見せるファイルの示し方（読ませる物は comark の Markdown で書く、絶対パスの書き方と、読む物の履歴 agent-files への登録）。返事や報告で、ユーザーにファイルやパスを示す時に、依頼の言葉がなくても使う。作った md・HTML・画像・ログの場所を伝える時も同じ。
---

# show-file

仕事は1つ: ユーザーに示すファイルを、読みやすく、その場で開けて、後からも選べるようにする。

リードでも、作業者でも、ふつうのセッションでも同じ。作業者がリードに返すパスは、書き方だけ守ればよい。

## 読ませる物は comark の Markdown

ユーザーに読ませる物（設計の案・調査の報告・比較の1枚など）は、comark の Markdown（`.md`）で書く。リポジトリや vault に置く文書（README、docs/plans、ノート）は、その場所の形式のまま。

`agent-files add` が `.md` を comark-ui で描き、部品と Mermaid の図と CSS を中に入れた、外のファイルを読まない1枚の HTML にして写す。CSS・画像・スクリプトのファイルは作らない。1ファイルで完結するので、GitHub の PR・issue の artifact にもそのまま付けられる。

部品の例（comark-ui）:

````md
# 題（結論を1文）

::card-group
:::card{title="いま" icon="lucide:file-x" color="error"}
困りごとと、その実物。
:::

:::card{title="変えた後" icon="lucide:check" color="info"}
直した形。
:::
::

> [!NOTE]
> 注記。向きの違う補足は引用の記法で出す。

| 案 | 大きさ | 弱いところ |
|---|---|---|
| A | 小 | … |

```mermaid
flowchart LR
  A[書く] --> B[agent-files add] --> C[1枚の HTML]
```
````

- 図は Mermaid だけ。comark-ui が手元で描く。Kroki（plantuml・graphviz・d2・dbml の fence）は使わない（図の元の文が外のサーバーへ出るため、有効にしていない）
- 表・コード・見出しはふつうの Markdown。表は比べる時、カードは「いま → 変えた後」のように対で見せる時に使う
- 描けない記法は、そのままコードとして出る。直前に `agent-files add` して、写しを開いて確かめる

直接 HTML を書く道も残す。その時は `<link rel="stylesheet" href="agent-files.css">` を入れるだけにする（`agent-files add` が CSS を中に入れた1枚にして写す）。画像やスクリプトは、データ URI かインラインにして、同じフォルダのファイルを読ませない。

## パスの書き方

コピーしてそのまま開けるようにする（区切りの無い1行なら、選ぶのも貼るのも1回で済む）。

- 返事の最後に、1行に1つ、完全な絶対パスだけの行で書く
- フォルダとファイル名を分けて書かない。`~` や相対パスに縮めない
- 本文や表ではファイル名で呼んでよい。開くためのパスは最後の行に置く

## agent-files に足す

後から `agent-files` で選べるようにする。`agent-files` が無い環境（`command -v agent-files` が通らない）では飛ばして、パスの書き方だけ守る。

返事を書く前に、示すファイルを1つずつ足す。

```
agent-files add --from <自分の名前> <パス> "<題>"
```

- 名前は `hc get $HC_TERMINAL_ID` の `labels.name`。無ければ `--from` ごと省く
- `.md` は描いた HTML の写しを取る。`/private/tmp`（`/tmp`）の下の物と、`agent-files.css` を読む HTML も写しを取る（`agent-files.css` は中に入る）。写しは後の書き換えを映さないので、直したら足し直す（一覧は1行のまま）

## ユーザー側の開き方

「開き方は？」と聞かれた時や、案内する時に使う。herdr-app の中の話で、外ではパスをそのまま開いてもらう。

- `agent-files` を打つと、示した物を新しい順に選んで読める（HTML はブラウザ、画像はプレビュー。`.md` で足した物は HTML になるのでブラウザ）。リードを閉じた後の分も残る
