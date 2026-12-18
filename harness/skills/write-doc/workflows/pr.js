export const meta = {
  name: 'pr',
  description: 'PR の説明を、差分から事実を集めて pr の型で書き（中身は write-doc に任せる）、同じ中身を1枚にした comark の md も作る',
  whenToUse: 'PR の説明を書く・書き直すとき。呼ぶ側は、リポジトリの場所と比べる先のブランチを渡す。テストの結果や今の本文は、持っていれば渡す。返り値の onePage（md）を PR の Artifacts に付ける手順は write-doc スキルの「PR の1枚を付ける」',
  phases: [
    { title: 'write-doc', detail: 'pr の型の骨組みと、差分から集める事実の一覧を write-doc に渡す' },
    { title: '1枚', detail: '仕上がった説明だけから、カード・表・図の comark の md を1枚書く（調べ直さない）' },
  ],
}

// args の形（repo 以外は省略できる）:
// {
//   repo:     '/path/to/repo',             // 差分を読むリポジトリ（作業ツリー）
//   base:     'main',                       // 比べる先。差分は git diff <base>...HEAD
//   brief:    'PR の説明。読み手は…',       // 省略時は「レビューする人が 1 分で掴む」
//   context:  '言葉の定義、決まったこと',   // 全部の節に共通の前提
//   current:  '今の PR の本文',             // 書き直すとき。gh pr view の本文を呼ぶ側が渡す
//   facts:    { A, B, C, D: ['事実（根拠）'] }  // 持っている事実。D（確かめ方）にはテストの結果を入れる
//   sections: [...],                        // 骨組みを変えるときだけ。省略時は下の 4 節
//   maxChars: 8000,
//   models:   { facts, write, read, revise, onePage },
//   onePage:  '/tmp/pr-<repo の名前>.md',   // 1枚の md を書く場所。省略時はこの一時の場所
// }
//
// 返り値: write-doc の返り値（markdown, chars, left, cold_read）＋ onePage（書いた md の絶対パス）
//
// この workflow は呼ぶ側（helm など）を知らない。受け取るのは args だけ。PR には何も上げない（上げるのは呼ぶ側が、ユーザーの了承の後に）。
// 中身は write-doc の workflow がする。ここで決めるのは、PR の骨組みと、差分から集める事実と、1枚の形だけ。

const A = args || {}
if (!A.repo) throw new Error('args.repo（差分を読むリポジトリの場所）が要ります')
const BASE = A.base || 'main'
const DIFF = `${A.repo} の git diff ${BASE}...HEAD と、そのファイルの中身`
const ONE_PAGE = A.onePage || `/tmp/pr-${A.repo.replace(/\/+$/, '').split('/').pop()}.md`
if (!ONE_PAGE.startsWith('/') || !ONE_PAGE.endsWith('.md')) throw new Error(`args.onePage は .md の絶対パスにしてください: ${ONE_PAGE}`)

const SECTIONS = A.sections || [
  {
    id: 'A', title: '背景と範囲',
    decide: '何を足し、どこまで動き、今の挙動は変わるかを最初の 2 文で言い、なぜ要るかと、この PR でやっていないことを並べる',
    shape: '文 ＋ 箇条書き（やっていないこと）。見出しは「このPRの背景」「このPRでやっていないこと」',
    from: ['## このPRの背景', '## このPRでやっていないこと'],
    needs: ['この差分で足したもの・変えたもの（ファイルの役割で）', '今の挙動が変わるか、変わらないならその理由', 'この差分に無いが、関係して後でやること（TODO、未実装の分岐、テーブルだけのもの）'],
  },
  {
    id: 'B', title: 'やったこと',
    decide: '何を、どう変えたかを、番号 3 つまでで言い、仕組みが要るなら流れの図と 1 つの例で見せる',
    shape: '番号 3 つまで ＋ 言葉の表（似た言葉が混ざるとき）＋ 構造か流れの図 ＋ 1 つの例の表',
    from: ['## このPRでやったこと'],
    needs: ['変えた所ごとの、前と後の動き', '新しく足した言葉・クラス・テーブルの役割', '流れ（リクエスト、データの変わり方）があるなら、その順と分かれ道'],
  },
  {
    id: 'C', title: '形を決めた判断と影響',
    decide: '形を決めた判断の理由と、今の挙動・データ・ほかの所への影響',
    shape: '判断の表（問い / 答え / 採らなかった案と理由）＋ 影響の箇条書き。見出しは「形を決めた判断」「影響」',
    from: ['## 形を決めた判断', '## 後方互換性', '## 影響'],
    needs: ['コードのコメントや設計の文書に残っている判断と、その理由', 'データの変更（migration）と、今あるデータへの影響', '触っていない所（今の挙動を残している所）'],
  },
  {
    id: 'D', title: '確かめ方',
    decide: '走らせたテストと結果、レビューする人が自分で確かめる手順',
    shape: 'コードブロック（実行したコマンド）＋ 結果 1 文 ＋ 手順の番号。見出しは「確かめ方」',
    from: ['## 確かめ方'],
    needs: ['この差分に関係する spec のファイルと、何を確かめているか', 'レビューする人が手元で確かめやすい手順'],
  },
]

phase('write-doc')
const doc = await workflow('write-doc', {
  brief: A.brief || 'GitHub の PR の説明文。読み手はこの PR をレビューするエンジニア。1 分で、何のための変更で、どこまで動き、何を見ればよいかを掴み、レビューの観点を決める。',
  type: 'pr',
  context: [A.context, '- まだ push していない変更は書かない\n- 経緯は書かない。今の差分が何をするかだけ\n- 見出しは ##'].filter(Boolean).join('\n'),
  maxChars: A.maxChars || 8000,
  sources: [DIFF],
  sections: SECTIONS,
  current: A.current,
  facts: A.facts,
  models: A.models,
})

// ── 1枚: 説明と同じ事実を、1画面で掴める comark の md にする ──
phase('1枚')
const onePage = await agent(
  `PR の説明（下）を、レビューする人が1画面で掴める1枚の Markdown にして、${ONE_PAGE} に書く（このファイルだけを書く。ほかは書かない・消さない）。

書き方は ~/.claude/skills/show-file/SKILL.md の「読ませる物は comark の Markdown」（comark-ui の部品・表・Mermaid）。それだけを読む。リポジトリや差分は読まない。事実は下の説明にある物だけ使い、足さない・調べ直さない。

形:
- 1行目は # 題。この PR が何をするかを結論の1文で
- 何が変わったか: 前と後を ::card-group のカードの対で（変わり方が1つで済むなら表でもよい）
- なぜ: 2〜3文
- どう確かめたか: 実行したコマンドと結果（説明にある物だけ）
- 見てほしい所: レビューで見てほしい判断や影響を、番号で3つまで
- 流れや構造が説明にあるなら Mermaid の図を1つ。無ければ図は作らない。Kroki（plantuml・graphviz・d2・dbml）は使わない
- 説明より短く。1画面に収まらない細部は載せない

PR の説明:
---
${doc.markdown}
---

書いたファイルの絶対パスを返す。`,
  { label: '1枚', phase: '1枚', schema: { type: 'object', properties: { path: { type: 'string' } }, required: ['path'] }, ...(A.models?.onePage ? { model: A.models.onePage } : {}) },
)

return { ...doc, onePage: onePage.path }
