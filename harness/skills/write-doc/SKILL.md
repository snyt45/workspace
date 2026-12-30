---
name: write-doc
description: ユーザーや外の人が読む読み物（調べ物・設計のページ、資料、議題、PR の説明）を、リードが書かずに workflow write-doc で作る。リードは依頼文か骨組みを書くだけで、本文は新しいエージェントが書き、会話を見ていない読み手が読み、直す。「〜をページにして」「〜を調べてページにして」「〜を設計してページにして」「資料にして」「議題」「PR の説明」「write-doc」といった、出す物の言葉で使う。データの修正は toypo-nicchoku。
---

# write-doc

仕事は1つ: 読み物を、リードが本文を書かずに workflow write-doc で作る。長い会話の中のリードは細部に引っぱられるので、リードが書くのは依頼文か骨組みだけ。

## どれで作るか

| 頼み | リードが用意する物 | 呼ぶ物 |
|---|---|---|
| ページにして（調べる・設計する） | 依頼文のファイル | Workflow `write-doc`、args `{type: 'research', briefPath}` |
| 資料にして・議題 | 骨組み。ユーザーと合意してから | Workflow `write-doc`、args `{type: 'briefing' か 'agenda', brief, sections, …}` |
| PR の説明 | リポジトリと比べる先のブランチ | Workflow `pr`、args `{repo, base}`。説明の markdown と、同じ中身を1枚にした md のパス（onePage）が返る |

骨組みの例（`maxChars`・`sources`・`context`・`current`・`facts` は省ける）:

```js
{ type: 'agenda', brief: '何の文書か。読み手は誰で、何を決めるか（1〜3文）',
  sections: [
    { id: 'A', title: '問題', decide: '決めないと何が困るかを1文で言う', shape: '文1〜3', needs: ['今の挙動', 'その根拠'] },
    { id: 'B', title: '方針の案', decide: '案を1文で言い、決め方を1文で言う', shape: '文 ＋ 表', needs: ['案ごとの違い'] },
  ] }
```

`id` は節の目印、`decide` は節で決めること1文、`shape` は表の形、`needs` は確かめる事実。PR の説明を作った後に onePage を PR に付けるなら、`pr-artifact.md` を読む。

## 引数と返り値

骨組みから書く側（type が agenda・briefing・pr）:

| 引数 | 中身 |
|---|---|
| `brief` | 何の文書か。読み手は誰か。読み手は何を決めるか（1〜3文） |
| `type` | writing-rules の `types/<type>.md` |
| `sections` | `{ id, title, decide, shape, needs, from }`。`from` は今の文書の見出しで、その節の部分を事実を集める役に渡す |
| `context` | 全部の節に共通の前提（言葉の定義、決まったこと） |
| `maxChars` | 文書全体の字数の上限（既定 8000） |
| `sources` | 事実を確かめてよい場所 |
| `current` | 今の文書（直すとき） |
| `facts` | `{ <節の id>: ['事実（根拠）'] }`。ある節は事実集めを飛ばす。テストの結果など、呼ぶ側が持つ事実を渡す |
| `models` | `{ facts, write, read, revise }`。read は、読み手の `claude -p` と、読み手を走らせる役（`run-readers`）のモデル。省略時は read だけ haiku、ほかはセッションのモデル |

返り値は `markdown`、`chars`、`left`、`findings`、`fresh_eyes`、`fresh_eyes_failed`、`lint`。`lint` は直す役が返す前に打った `lint.rb` に残った指摘で、指摘が無ければ空。`findings` は `{ total, fixed, unfixed, unaccounted }`（指摘の数、直した数、left に入れた数、直し役がどちらにも入れなかった番号）。直さなかった指摘と unaccounted は、全部が `left` に理由つきで入る。

type research は、引数が `briefPath` と `models` で、返り値は `url`、`question`、`conclusion`、`left`、`findings`、`fresh_eyes`、`fresh_eyes_failed`、`page_check`、`page_check_ng`。

PR の説明（workflow `pr`）の引数は、`repo` が必須。`base`（既定 main）、`brief`、`context`、`current`、`maxChars`、`sections`、`models`（`onePage` で1枚を書くモデルも選べる）は省ける。`repo` は write-doc にも渡され、直す役の `lint.rb` が開けないパスを見るのに使う。`facts` は節 A・B・C・D ごとに渡し、D（確かめ方）にテストの結果を入れる。`onePage` は1枚の md の絶対パス（既定は `/tmp/pr-<リポジトリの名前>.md`）。返り値は write-doc の返り値と `onePage`。PR には何も上げない。

## 作りの決まり

- 指示文は `prompts/` に1役1ファイル。workflow は、そのファイルを読ませ、その回の値だけを渡す
- 読み手は `scripts/read_reviews.rb` が立てる `claude -p --safe-mode` の別プロセス。workflow のエージェントには呼んだ側の依頼が届くので、読み手をエージェントにしない。workflow の `run-readers` 役は、このスクリプトを打って答えをそのまま返すだけ。読めなかった読み手は1回だけ読み直す
- 並べるのは事実集めと、初見レビュー（読み手と、実例と順番を見る読み手）だけ。書くのは文書全体を 1 体で（節ごとに書くと、全体の長さと言葉がそろわない）
- 書く・直すは、渡した事実と字数の上限だけで、何を載せないかを決める
- テストは workflow の中で回さない。呼ぶ側が裏で先に回し、結果を `facts` で渡す
- `lint.rb` は直す役が返す前に1回打つ（`--type` と、呼ぶ側が渡したリポジトリの場所を `--repo` で渡す）。見つかった所を直し、残った指摘は返り値の `lint` に入れる
- どのエージェントもファイルを書かない。返すのは返り値だけ（呼ぶ側の下書きを上書きしないため）。例外は research の書き役と直し役、下書きを自分の一時フォルダの新しいファイルに書く文書の書き役（読み手と直し役はそのファイルを読む）、lint に渡すためだけに自分の一時フォルダの新しいファイルを書く文書の直し役、`onePage` を書く役

## 調べ物のページの手順

1. 依頼文をファイルに書く（下の「書き方」）。枠や空欄のひな形は使わない（空欄を埋めただけの依頼文からは、使えるページができない）
2. 検査する。ng が0になるまで直す
   ```
   ~/.claude/skills/write-doc/scripts/brief_check.rb <brief.md>
   ```
3. Workflow `write-doc` を type research で呼ぶ。1体が調べて Artifact に書き、会話を見ていない読み手が読み、直し、最後に page_check（`scripts/page_check.rb`）を当てる
4. ユーザーに、URL・結論の1文・page_check の ng（あれば検査の名前と値）を返す。ng は知らせで、出来の判断はユーザー

## 書き方

- 題は、中心の問い1つ。ユーザーの言葉のまま立て、抽象を上げない
- 「ユーザーの頼み（言葉のまま）」に、頼みと、退けた案への言葉を入れる。会話の記録と一字一句同じにする（誤字も直さない）。記録の発言は type が user の text、AskUserQuestion の答えは tool_result の中にある
- リードが前に答えていたら「そのまま採らず、ゼロから調べる」と書く
- 調べることは5つ以下の番号付き。どの問いにも、括弧の見立てか例を付ける（手本の資料のどの考えを当てはめるか、決まる物と決まらない物の境目、外の分野、使える実物、ユーザーが止まった実例）
- 「読まない物」: 同じ題の前の版や、比べる相手のページと依頼文
- 出す物は短く: 結論（推す形を1段落）、保証すること・しないこと、最初の一歩、比べた案と退けた理由、出典（読んでいない物は書かない）
- ページの指示に、次の2つをそのまま入れる: 「このページ自体が『不要な情報を削ぎ落とし、必要な情報のみ、読みやすい順序』の手本になるように」「用語は初出で一言説明し、内輪の言葉を作らない」。あわせて、読むのはユーザー1人・日本語・先に結論と全体の図

## 検査の上限

品質の2文は、外さない。手本の資料は、その題でユーザーが考え方の元に挙げた資料。挙げていれば、依頼文の「読んでよい物」にパスで書き、外さない。挙げていなければ書かない。品質の2文が無いと、最初の文が分からないページになる。手本の資料が無いと、はっきり分かりにくくなる（資料の抜けは brief_check では止まらない）。

上限の由来は、各スクリプトの冒頭にある。
