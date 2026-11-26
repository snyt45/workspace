export const meta = {
  name: 'doc',
  description: '合意した骨組みから、事実を節ごとに並べて集め、全体を 1 体で書き、冷えた目で読み、直す',
  whenToUse: '外に出す文書（Notion の資料、PR の説明、議題）を書くとき。骨組み（節ごとに決めること 1 文、表の形、要る事実）をユーザーと合意したあとに回す',
  phases: [
    { title: '事実', detail: '節ごとに、needs だけをコードで確かめる（args.facts にある節は飛ばす）' },
    { title: '下書き', detail: '文書全体を 1 体が、事実だけで、字数の上限の中で書く' },
    { title: '冷えた目', detail: '会話を見ていない読み手が、下書きだけを読む' },
    { title: '直し', detail: '止まった所を事実だけで直し、上限の中に収める' },
  ],
}

// args の形:
// {
//   brief:    '何の文書か。読み手は誰か。読み手は何を決めるか（1〜3 文）',
//   type:     'agenda' | 'briefing' | 'pr' | null   // essence の types/<type>.md
//   context:  '全部の節に共通の前提（言葉の定義、決まったこと）。省略可',
//   maxChars: 8000,                                 // 文書全体の字数の上限
//   sources:  ['事実を確かめてよい場所'],
//   sections: [{ id, title, decide: 'この節で決めること 1 文', shape: '表の形', needs: ['要る事実'], from: ['今の文書の見出し'] }],
//   current:  '今の文書（直すとき）。sections[].from に見出しを書くと、その節の部分を事実の役に渡す'
//   facts:    { <section id>: ['事実（根拠）'] }   // ある節は事実の段を飛ばす。テストの結果など、呼ぶ側が持っている事実を渡す
//   models:   { facts, write, read, revise }      // 省略時は read だけ haiku、ほかはセッションのモデル
// }
//
// 品質と速さの決まり:
// - 並べるのは事実集めだけ。書くのは文書全体を 1 体で（節ごとに書くと、全体の長さと言葉がそろわない）
// - 書く・直すは道具を使わない。渡した事実と字数の上限だけで、何を載せないかを決める
// - テストや lint は workflow の中で回さない。呼ぶ側が裏で先に回し、結果を facts で渡す
// - どのエージェントもファイルを書かない。返すのは返り値だけ（呼ぶ側の下書きを上書きしないため）
// - コードブロック（SQL など）は字数に数えず、書き役も直し役も消さない
// - 返ってきた markdown は、呼ぶ側が lint.py を 1 回通してから見せる（箇条書きの後の空行抜けなど、形の崩れを拾う）

const NO_WRITE = 'ファイルは書かない・消さない・動かさない（一時ファイルも作らない）。結果は返り値だけで返す。'
const KEEP_CODE = 'コードブロック（``` で囲んだ部分。SQL やコマンド）は、消さず中身も変えない。字数の上限には数えない。'

const A = args || {}
const M = Object.assign({ read: 'haiku' }, A.models || {})
const opt = (o, key) => (M[key] ? { ...o, model: M[key] } : o)
const SECTIONS = A.sections || []
if (!SECTIONS.length) throw new Error('args.sections が空です。先に骨組みを合意してください')

const ESSENCE = '~/.claude/skills/essence'
const RULES = `${ESSENCE}/SKILL.md の「原則」、${ESSENCE}/examples.md（ユーザーが分かりやすいと言った手本。文の長さ、つなぎ方、表や図の置き方をここに合わせる）${A.type ? `、${ESSENCE}/types/${A.type}.md` : ''}`
const MAX = A.maxChars || 8000
const SOURCES = (A.sources || ['作業ディレクトリ']).join('、')
const GIVEN = A.facts || {}
const CURRENT = A.current || ''
// 今の文書から、見出しで始まる部分を切り出す（次の同じ深さか浅い見出しまで）
const slice = heads => {
  const lines = CURRENT.split('\n')
  return (heads || []).map(h => {
    const i = lines.findIndex(l => l.startsWith(h))
    if (i < 0) return ''
    const depth = lines[i].match(/^#+/)[0].length
    const j = lines.findIndex((l, k) => k > i && /^#+ /.test(l) && l.match(/^#+/)[0].length <= depth)
    return lines.slice(i, j < 0 ? undefined : j).join('\n')
  }).filter(Boolean).join('\n\n')
}

const LIST = { type: 'object', properties: { facts: { type: 'array', items: { type: 'string' } } }, required: ['facts'] }
const TEXT = { type: 'object', properties: { markdown: { type: 'string' }, left: { type: 'array', items: { type: 'string' } } }, required: ['markdown', 'left'] }
const READ = {
  type: 'object',
  properties: {
    sections: { type: 'array', items: { type: 'object', properties: {
      title: { type: 'string' }, can_answer: { type: 'boolean' }, answer: { type: 'string' },
    }, required: ['title', 'can_answer', 'answer'] } },
    stops: { type: 'array', items: { type: 'object', properties: { kind: { type: 'string', enum: ['stop', 'noise', 'flow', 'shape'] }, quote: { type: 'string' }, why: { type: 'string' } }, required: ['kind', 'quote', 'why'] } },
  },
  required: ['sections', 'stops'],
}

const bullets = xs => xs.map(f => `- ${f}`).join('\n') || '- 無し'

// ── ① 事実: 節ごとに並べて集める ──
phase('事実')
const facts = await parallel(SECTIONS.map(s => () => (GIVEN[s.id]
  ? Promise.resolve(GIVEN[s.id])
  : agent(
    `文書の「${s.title}」の節を書くための事実を確かめる。書くのは別の人。あなたは事実と根拠だけを返す。

文書: ${A.brief}
調べてよい場所: ${SOURCES}

確かめること:
${bullets(s.needs || [s.decide])}
${s.from ? `\n今の文書のこの部分（行ごとに照合し、違う行は正しい中身を返す）:\n---\n${slice(s.from)}\n---\n` : ''}

決まり:
- 1 つの事実を 1 行で書き、末尾に根拠（ファイル:行、コマンドと結果の要点）を括弧で付ける
- 上の一覧に無いことは調べない。同じファイルを何度も開かない
- 確かめられなかったものは「未確認: 〜」と書く
- ${NO_WRITE}`,
    opt({ label: `事実:${s.id}`, phase: '事実', schema: LIST }, 'facts'),
  ).then(r => r.facts))))

const plan = SECTIONS.map((s, i) => `### ${s.title}
- この節で決めること: ${s.decide}
- 表の形: ${s.shape}
- 使ってよい事実:
${bullets((facts[i] || []).filter(f => !f.startsWith('未確認')))}`).join('\n\n')

// ── ② 下書き: 全体を 1 体で ──
phase('下書き')
const draft = await agent(
  `文書を 1 本書く。読んでよいのは ${RULES} だけ。コードやコマンドは触らない。${NO_WRITE}${KEEP_CODE}

文書: ${A.brief}
${A.context ? `共通の前提:\n${A.context}\n` : ''}字数の上限: 全体で ${MAX} 字。上限に収めるために、読み手が判断に使わない事実は載せない。事実を全部使う必要は無い

${CURRENT ? `今の文書（これを直す。事実と違う所は事実に合わせ、それ以外の行は消さずに残す）:\n---\n${CURRENT}\n---\n\n` : ''}節ごとの骨組みと、使ってよい事実（これ以外の事実は書かない）:

${plan}

Markdown で文書全体を返す。読み手に要るのに事実が無いものは left に。`,
  opt({ label: '書く', phase: '下書き', schema: TEXT }, 'write'),
)

// ── ③ 冷えた目 ──
phase('冷えた目')
const read = await agent(
  `あなたはこの文書を初めて読む人。会話も経緯も知らない。下の文書だけを読む。ツールは使わない。

この文書の読み手: ${A.brief}

---
${draft.markdown}
---

1. 節ごとに、次の問いに答えられるか。答えられるなら、あなたの答えを 1〜2 文で
${SECTIONS.map(s => `   - ${s.title}: ${s.decide}`).join('\n')}
2. 次の 4 つを、本文から引用して、なぜかを書く。kind にどれかを入れる
   - stop: 読んで止まった所（言葉の意味が分からない、表の列が誰に当てはまるか分からない、例が無くて想像できない）
   - noise: 消しても、読み手の判断も理解も変わらない文や行
   - flow: 前の文から次の文へつながらない所、話が急に飛ぶ所
   - shape: 文で書いているが、表・図・箇条書きのほうが早く読める所（または逆）

直し方は書かない。`,
  opt({ label: '読む', phase: '冷えた目', schema: READ }, 'read'),
)

// ── ④ 直し ──
phase('直し')
const final = await agent(
  `文書を直す。読んでよいのは ${RULES} だけ。コードやコマンドは触らない。${NO_WRITE}${KEEP_CODE}

文書: ${A.brief}
字数の上限: 全体で ${MAX} 字

今の下書き:
---
${draft.markdown}
---

初めて読んだ人の結果:
${read.sections.map(x => `- ${x.title}: ${x.can_answer ? '答えられた' : '答えられない'}（${x.answer}）`).join('\n')}
止まった所:
${read.stops.map(x => `- [${x.kind}]「${x.quote}」: ${x.why}`).join('\n') || '- 無し'}

使ってよい事実（これ以外は足さない）:

${plan}

読んだ人の指摘を直す。stop は分かるように、noise は消し、flow はつなぎ、shape は器を変える。上限の中に収めた Markdown を返す。直せなかった所は left に。`,
  opt({ label: '直す', phase: '直し', schema: TEXT }, 'revise'),
)

return {
  markdown: final.markdown,
  chars: final.markdown.length,
  left: [...draft.left, ...final.left],
  cold_read: read,
}
