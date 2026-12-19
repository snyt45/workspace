# comark の書き方

ユーザーに読ませる Markdown（`.md`）の書き方。`agent-files add` が `.md` を comark-ui で描き、部品と Mermaid の図と CSS を中に入れた、外のファイルを読まない1枚の HTML にして写す。CSS・画像・スクリプトのファイルは作らない。1ファイルで完結するので、GitHub の PR・issue の artifact にもそのまま付けられる。

## 部品の見本

````md
# 題（結論を1文）

::card-group
:::card{title="いま"}
困りごとと、その実物。
:::

:::card{title="変えた後"}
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

## 決まり

- 図は Mermaid だけ。comark-ui が手元で描く。Kroki（plantuml・graphviz・d2・dbml の fence）は、図の元の文が外へ出るため使わない
- カードのアイコンと外の画像は出ない。見せたい画像はデータ URI で入れる（`![説明](data:image/png;base64,…)`）
- 表・コード・見出しはふつうの Markdown。表は比べる時、カードは「いま → 変えた後」のように対で見せる時に使う
- 描けない記法は、そのままコードとして出る。直前に `agent-files add` して、写しを開いて確かめる
- 直接 HTML を書く時は、`<link rel="stylesheet" href="agent-files.css">` を入れるだけにする。画像やスクリプトは、データ URI かインラインにして、外のファイルを読ませない
