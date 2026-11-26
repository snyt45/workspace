export const meta = {
  name: 'doc',
  description: '合意した骨組みと事実から、節ごとに下書き・冷えた目の読み・直しを並べて回す',
  whenToUse: '外に出す文書（Notion の資料、PR の説明、議題）を書くとき。骨組み（節ごとに決めること 1 文と表の形）をユーザーと合意したあとに回す',
  phases: [
    { title: '事実', detail: 'args.facts が無いときだけ、1 体でまとめて集める' },
    { title: '下書き', detail: '節ごとに、渡された事実だけで書く' },
    { title: '冷えた目', detail: '会話を見ていない読み手が、下書きだけを読む' },
    { title: '直し', detail: '止まった所を、渡された事実だけで直す' },
  ],
}

// args の形:
// {
//   brief:    '何の文書か。読み手は誰か。読み手は何を決めるか（1〜3 文）',
//   type:     'agenda' | 'briefing' | 'pr' | null   // essence の types/<type>.md
//   context:  '全部の節に共通の前提（言葉の定義、決まったこと）。省略可',
//   sections: [{ id, title, decide: 'この節で決めること 1 文', shape: '表の形（列の名前）', needs: ['要る事実'] }],
//   facts:    { <section id>: ['事実（根拠）', ...], common: [...] }   // 渡せば事実の段を飛ばす（速い）
//   sources:  ['facts が無いとき、調べてよい場所']
//   models:   { facts, write, read, revise }   // 省略時 sonnet / sonnet / haiku / sonnet
// }
//
// 速さのための決まり:
// - 事実はできるだけ args.facts で渡す。呼ぶ側がすでに知っている事実を、エージェントに調べ直させない
// - 下書き・読み・直しの段は、コードもコマンドも触らない。渡された文字だけで仕事をする
// - lint とテストは、workflow のあとに呼ぶ側が 1 回だけ回す

const A = args || {}
const M = Object.assign({ facts: 'sonnet', write: 'sonnet', read: 'haiku', revise: 'sonnet' }, A.models || {})
const SECTIONS = A.sections || []
if (!SECTIONS.length) throw new Error('args.sections が空です。先に骨組みを合意してください')

const ESSENCE = '~/.claude/skills/essence'
const RULES = `${ESSENCE}/SKILL.md の「原則」${A.type ? `と ${ESSENCE}/types/${A.type}.md` : ''}`
const NO_TOOLS = `読んでよいのは ${RULES} だけ。コードやコマンドは触らない。`

const FACTS = {
  type: 'object',
  properties: {
    sections: { type: 'array', items: { type: 'object', properties: {
      id: { type: 'string' },
      facts: { type: 'array', items: { type: 'string' } },
      unverified: { type: 'array', items: { type: 'string' } },
    }, required: ['id', 'facts', 'unverified'] } },
    common: { type: 'array', items: { type: 'string' } },
  },
  required: ['sections', 'common'],
}
const TEXT = {
  type: 'object',
  properties: { markdown: { type: 'string' }, left: { type: 'array', items: { type: 'string' } } },
  required: ['markdown', 'left'],
}
const READ = {
  type: 'object',
  properties: {
    can_answer: { type: 'boolean' },
    answer: { type: 'string' },
    stops: { type: 'array', items: { type: 'object', properties: { quote: { type: 'string' }, why: { type: 'string' } }, required: ['quote', 'why'] } },
  },
  required: ['can_answer', 'answer', 'stops'],
}

// ── 事実: 渡されていなければ、1 体でまとめて集める ──
let facts = A.facts
let unverified = {}
if (!facts) {
  phase('事実')
  const needs = SECTIONS.map(s => `- ${s.id}（${s.title}）: ${(s.needs || [s.decide]).join(' / ')}`).join('\n')
  const got = await agent(
    `文書を書くための事実を集める。書くのは別の人。あなたは事実と根拠だけを返す。

文書: ${A.brief}
調べてよい場所: ${(A.sources || ['作業ディレクトリ']).join('、')}

節ごとに要る事実:
${needs}

決まり:
- 1 つの事実を 1 行で。末尾に根拠（ファイル:行、コマンドと結果の要点）を括弧で付ける
- 上の一覧に無い事実は集めない。同じファイルを何度も開かない
- 確かめられなかったものは unverified に入れる
- 複数の節で使う事実は common に入れる`,
    { label: '事実', phase: '事実', schema: FACTS, model: M.facts },
  )
  facts = { common: got.common }
  for (const s of got.sections) { facts[s.id] = s.facts; unverified[s.id] = s.unverified }
}

const outline = SECTIONS.map(s => `- ${s.title}: ${s.decide}`).join('\n')
const factsFor = s => [...(facts.common || []), ...(facts[s.id] || [])].map(f => `- ${f}`).join('\n') || '- 無し'

// ── 節ごとに 下書き → 冷えた目 → 直し ──
const results = await pipeline(
  SECTIONS,
  s => agent(
    `文書の 1 節を書く。${NO_TOOLS}

文書: ${A.brief}
${A.context ? `共通の前提:\n${A.context}\n` : ''}全体の骨組み（ほかの節は別の人が書く。重ねて書かない）:
${outline}

この節: ${s.title}
この節で決めること: ${s.decide}
表の形: ${s.shape}

使ってよい事実（これ以外の事実は書かない。足りない事実は left に入れる）:
${factsFor(s)}

Markdown で、この節だけを返す。`,
    { label: `書く:${s.id}`, phase: '下書き', schema: TEXT, model: M.write, effort: 'low' },
  ),
  (w, s) => agent(
    `あなたはこの文書を初めて読む人。会話も経緯も知らない。下の節だけを読む。ツールは使わない。

この文書の読み手: ${A.brief}

---
${w.markdown}
---

1. この節を読んで「${s.decide}」に答えられるか。答えられるなら、あなたの答えを 1〜2 文で
2. 読んで止まった所。言葉の意味が分からない、表の列が誰に当てはまるか分からない、例が無くて想像できない、前の文とつながらない、など。本文から引用し、なぜ止まったかを書く

直し方は書かない。止まった所だけを返す。`,
    { label: `読む:${s.id}`, phase: '冷えた目', schema: READ, model: M.read, effort: 'low' },
  ).then(r => ({ w, r })),
  ({ w, r }, s) => agent(
    `文書の 1 節を直す。${NO_TOOLS}

この節で決めること: ${s.decide}
表の形: ${s.shape}
${A.context ? `共通の前提:\n${A.context}\n` : ''}
今の下書き:
---
${w.markdown}
---

初めて読んだ人が止まった所:
${r.stops.map(x => `- 「${x.quote}」: ${x.why}`).join('\n') || '- 無し'}

使ってよい事実（これ以外の事実は足さない）:
${factsFor(s)}

止まった所を直した Markdown を返す。事実が無くて直せなかった所は left に入れる。`,
    { label: `直す:${s.id}`, phase: '直し', schema: TEXT, model: M.revise, effort: 'low' },
  ).then(v => ({
    id: s.id, title: s.title, markdown: v.markdown,
    left: [...w.left, ...v.left], unverified: unverified[s.id] || [], cold_read: r,
  })),
)

const done = results.filter(Boolean)
const dropped = SECTIONS.filter(s => !done.find(d => d.id === s.id)).map(s => s.id)
if (dropped.length) log(`途中で止まった節: ${dropped.join(', ')}`)
return { sections: done, dropped, markdown: done.map(d => d.markdown.trim()).join('\n\n') }
