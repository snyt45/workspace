export const meta = {
  name: 'write-doc',
  description: '合意した骨組みか依頼文から、全体を 1 体で書き、冷えた目で読み、直す',
  whenToUse: '外に出す文書（Notion の資料、PR の説明、議題）を骨組みの合意のあとに書くとき。調べ物のページは type research で、brief_check を通した依頼文を渡す（入口は write-doc スキル）',
  phases: [
    { title: '事実', detail: '節ごとに、needs だけをコードで確かめる（args.facts にある節は飛ばす。research には無い）' },
    { title: '下書き', detail: '文書全体を 1 体が、事実だけで、字数の上限の中で書く（research は、依頼文から 1 体が調べて Artifact に書く）' },
    { title: '冷えた目', detail: '会話を見ていない読み手が、下書きだけを読む' },
    { title: '直し', detail: '止まった所を事実だけで直し、上限の中に収める（research は、直した後に公開したページへ page_check を当て、ng は返り値に入れる。止めない）' },
  ],
}

// args の形:
// {
//   brief:    '何の文書か。読み手は誰か。読み手は何を決めるか（1〜3 文）',
//   type:     'agenda' | 'briefing' | 'pr' | null   // writing-rules の types/<type>.md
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
// - どのエージェントもファイルを書かない。返すのは返り値だけ（呼ぶ側の下書きを上書きしないため）。research の書き役と直し役だけは例外
// - コードブロック（SQL など）は字数に数えず、書き役も直し役も消さない
// - 返ってきた markdown は、呼ぶ側が writing-rules の lint.rb を 1 回通してから見せる（箇条書きの後の空行抜けなど、形の崩れを拾う）

const NO_WRITE = 'ファイルは書かない・消さない・動かさない（一時ファイルも作らない）。結果は返り値だけで返す。'
const KEEP_CODE = 'コードブロック（``` で囲んだ部分。SQL やコマンド）は、消さず中身も変えない。字数の上限には数えない。'

const A = args || {}
const M = Object.assign({ read: 'haiku' }, A.models || {})
const opt = (o, key) => (M[key] ? { ...o, model: M[key] } : o)
const SECTIONS = A.sections || []

const WRITING_RULES = '~/.claude/skills/writing-rules'
const NIHONGO = '~/.claude/skills/nihongo'
const WRITE_RULES = `${WRITING_RULES}/SKILL.md の「原則」、${NIHONGO}/SKILL.md と ${NIHONGO}/references/technical-writing.md（食い違う所は writing-rules を優先）`
const RULES = `${WRITE_RULES}、${WRITING_RULES}/examples.md（ユーザーが分かりやすいと言った手本。文の長さ、つなぎ方、表や図の置き方をここに合わせる）${A.type ? `、${WRITING_RULES}/types/${A.type}.md` : ''}`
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

const coldReadResult = read => `初めて読んだ人の結果:
${read.sections.map(x => `- ${x.title}: ${x.can_answer ? '答えられた' : '答えられない'}（${x.answer}）`).join('\n')}
止まった所:
${read.stops.map(x => `- [${x.kind}]「${x.quote}」: ${x.why}`).join('\n') || '- 無し'}`
const WORDS = { type: 'object', properties: { page_read: { type: 'boolean' }, words: { type: 'array', items: { type: 'object', properties: { quote: { type: 'string' }, usual: { type: 'string' }, why: { type: 'string' } }, required: ['quote', 'usual', 'why'] } } }, required: ['page_read', 'words'] }
const wordReadPrompt = source => `あなたは、この文書に出てくる言葉だけを見る人。会話も経緯も知らない。${source}

1. 文書の中で、物や動作を指す言葉を書き出す。何度も出る普通の言葉も飛ばさない
2. 1つずつ、その分野の技術者がそれを普段何と呼ぶかと、別の物にも読めないかを比べる
3. 次のどちらかに当たる言葉だけを words に返す。意味が推せても返す
   - 決まった呼び名がある物を、別の言葉（言い換え・比喩・造語）で呼んでいる
   - この文書の文脈で読んで、実際に別の物と取り違える（辞書の上で別の意味があるだけなら返さない）
   普通に通じる日本語は返さない。quote は本文の引用、why は当たる理由、usual は技術者が会話で一番よく使う短い呼び名を1つだけ（括弧・併記・正式名称にしない）
コマンド名・ファイル名などの固有の名前と、引用した原文・コード・コマンドの出力は返さない。文書を読めなかったら page_read を false にし、words は空にする`
const withWords = (read, w) => ({
  ...read,
  page_read: read.page_read !== false && w.page_read,
  stops: [...read.stops, ...(w.page_read ? w.words.map(x => ({ kind: 'word', quote: x.quote, why: `${x.why}（普通の呼び名: ${x.usual}）` })) : [])],
})
const FIX_BY_KIND = `stop は分かるように、noise は消し、flow はつなぎ、shape は器を変える。構成を変えるのは shape の指摘がある所だけで、表や節は足さない。
word の呼び名は候補。その文に入れて読んで自然な呼び名を選び、合わなければ別の呼び名にするか、元のまま残す。置き換えるだけで、説明や括弧を足さない。置き換えて前より硬く・長くなるなら直さず left に書く。置き換えは引用の1か所だけでなくページ全体（文書全体）で行い、引用した原文・コード・コマンドの出力は変えない（${WRITING_RULES}/SKILL.md の原則 12）。指摘が的外れなら、直さずに left に理由を書く。
指摘された所のほかに、ページ全体を技術文書として読み、日本語として不自然な所（言葉の組み合わせ、比喩、造語、つながらない文、主語の抜け）も直す。自然な文、意味、数字、条件、確かさは変えない。`

// ── 調べ物のページ（type: 'research'）: 骨組みの代わりに依頼文。1体が調べて Artifact に書き、冷えた目が読み、直し、page_check を当てる ──
// args: { type: 'research', briefPath: '依頼文のファイル（brief_check を通した物）', models }
// この段だけは、書き役と直し役がページのファイルを書いて Artifact に公開する（NO_WRITE の例外）
if (A.type === 'research') {
  if (!A.briefPath) throw new Error('args.briefPath（brief_check を通した依頼文のファイル）が要ります')
  const GP = { agentType: 'general-purpose' }
  const fetchPage = url => `Artifact の read（action: "read"、url: ${url}、paths: ["index.html"]）で公開されたページを保存し、そのファイルを読む`
  const PAGE = { type: 'object', properties: { url: { type: 'string' }, question: { type: 'string' }, conclusion: { type: 'string' } }, required: ['url', 'question', 'conclusion'] }
  const PAGE_READ = {
    ...READ,
    properties: { page_read: { type: 'boolean' }, ...READ.properties },
    required: ['page_read', ...READ.required],
  }
  const FIXED = {
    type: 'object',
    properties: { url: { type: 'string' }, left: { type: 'array', items: { type: 'string' } }, page_check_stdout: { type: 'string' } },
    required: ['url', 'left', 'page_check_stdout'],
  }
  const SPEED = `コードをわざと壊して試す検査（mutation testing）はしない。1つで30秒を超えるコマンドは待たず、裏で走らせて、その間に書き進める。`
  const WIDTHS = `公開する前に、幅 2400・1200・400 の3つで同時に描いて、崩れ（本文が細くなる、はみ出す、重なる）を見て直す。`

  phase('下書き')
  const page = await agent(
    `依頼文 ${A.briefPath} を読み、そのとおりに調べて、Artifact のページを1枚公開する。依頼文にある報告（hc send）はしない。書く前に ${WRITE_RULES} を読む。${SPEED}${WIDTHS}代わりに、ページの url、依頼文の中心の問い（題）、結論の1文を返す。`,
    opt({ ...GP, label: '調べて書く', phase: '下書き', schema: PAGE }, 'write'))

  phase('冷えた目')
  const [read0, words] = await parallel([
    () => agent(
    `あなたはこのページを初めて読む人。会話も経緯も依頼文も知らない。${fetchPage(page.url)}。ページのほかは読まない。ページを読めたかを page_read に入れる（読めなかったら false にし、sections と stops は空にする）。

ページが答える問い: ${page.question}

1. この問いに答えられるか。sections に1つ（title は「中心の問い」）。答えられるなら、あなたの答えを 1〜2 文で
2. 次の 4 つを、本文から引用して、なぜかを書く。kind にどれかを入れる。直し方は書かない
   - stop: 読んで止まった所 / noise: 消しても判断も理解も変わらない文や行 / flow: 前の文から次へつながらない所 / shape: 表・図・箇条書きのほうが早く読める所（または逆）`,
    opt({ ...GP, label: '読む', phase: '冷えた目', schema: PAGE_READ }, 'read')),
    () => agent(wordReadPrompt(`${fetchPage(page.url)}。ページのほかは読まない。`),
      opt({ ...GP, label: '言葉', phase: '冷えた目', schema: WORDS }, 'read')),
  ])
  const read = withWords(read0, words)

  phase('直し')
  const fixed = await agent(
    `Artifact のページ ${page.url} を直し、同じ url に公開し直す。先に Artifact の read（action: "read"、url、path なし）で今の版を読み、結果が示すファイルを直して、url を付けて publish する。調べ直さず、ページにある事実だけで直す。直す前に ${WRITE_RULES} を読む。

${read.page_read || read.stops.length ? `${coldReadResult(read)}

${FIX_BY_KIND}` : '初めて読んだ人はページを読めなかったので、指摘は無い（止まった所が無かったのではない）。指摘による直しはしない。'}

直して公開したら、最後の仕事として、${fetchPage(page.url)}。保存したファイルに次のコマンドを1回だけ実行し、標準出力をそのまま page_check_stdout に入れる。
~/.claude/skills/write-doc/scripts/page_check.rb <保存したファイル>

公開した url と、直せなかった所（left）と page_check_stdout を返す。`,
    opt({ ...GP, label: '直す', phase: '直し', schema: FIXED }, 'revise'))

  return {
    url: fixed.url,
    question: page.question,
    conclusion: page.conclusion,
    left: fixed.left,
    cold_read: read,
    cold_read_failed: !read.page_read,
    page_check: fixed.page_check_stdout,
    page_check_ng: fixed.page_check_stdout.split('\n').filter(l => l.startsWith('ng')),
  }
}

if (!SECTIONS.length) throw new Error('args.sections が空です。先に骨組みを合意してください')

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
const [read0, words] = await parallel([
  () => agent(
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
  opt({ label: '読む', phase: '冷えた目', schema: READ }, 'read')),
  () => agent(wordReadPrompt(`ツールは使わない。下の文書だけを読む。\n\n---\n${draft.markdown}\n---`),
    opt({ label: '言葉', phase: '冷えた目', schema: WORDS }, 'read')),
])
const read = withWords({ ...read0 }, { ...words, page_read: true })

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

${coldReadResult(read)}

使ってよい事実（これ以外は足さない）:

${plan}

読んだ人の指摘を直す。${FIX_BY_KIND}上限の中に収めた Markdown を返す。直せなかった所は left に。`,
  opt({ label: '直す', phase: '直し', schema: TEXT }, 'revise'),
)

return {
  markdown: final.markdown,
  chars: final.markdown.length,
  left: [...draft.left, ...final.left],
  cold_read: read,
}
