export const meta = {
  name: 'write-doc',
  description: '合意した骨組みか依頼文から、全体を 1 体で書き、初見レビューで読み、直す',
  whenToUse: '外に出す文書（Notion の資料、PR の説明、議題）を骨組みの合意のあとに書くとき。調べ物のページは type research で、brief_check を通した依頼文を渡す（入口は write-doc スキル）',
  phases: [
    { title: 'Gather', detail: '節ごとに、needs だけをコードで確かめる（args.facts にある節は飛ばす。research には無い）' },
    { title: 'Draft', detail: '文書全体を 1 体が、事実だけで、字数の上限の中で書く（research は、依頼文から 1 体が調べて Artifact に書く）' },
    { title: 'Fresh Eyes', detail: '会話を見ていない読み手が、下書きだけを読む。言葉だけを見る読み手も並べて走らせる' },
    { title: 'Polish', detail: '止まった所と言葉の指摘を事実だけで直し、上限の中に収める（research は、直した後に公開したページへ page_check を当て、ng は返り値に入れる。止めない）' },
  ],
}

async function writeResearchPage() {
  if (!request.briefPath) throw new Error('args.briefPath（brief_check を通した依頼文のファイル）が要ります')

  phase('Draft')
  const page = await draftPage()

  phase('Fresh Eyes')
  const [freshEyesReview, wordsReview] = await parallel([
    () => reviewPageWithFreshEyes(page),
    () => reviewPageWords(page),
  ])
  const freshEyes = combineReviews(freshEyesReview, wordsReview)

  phase('Polish')
  const polished = await polishPage(page, freshEyes)

  return {
    url: polished.url,
    question: page.question,
    conclusion: page.conclusion,
    left: polished.left,
    fresh_eyes: freshEyes,
    fresh_eyes_failed: !freshEyes.page_read,
    page_check: polished.page_check_stdout,
    page_check_ng: failedChecks(polished.page_check_stdout),
  }
}

async function writeDocument() {
  if (!sections.length) throw new Error('args.sections が空です。先に骨組みを合意してください')

  phase('Gather')
  const facts = await gatherFacts()
  const outline = outlineWithFacts(facts)

  phase('Draft')
  const draft = await draftDocument(outline)

  phase('Fresh Eyes')
  const [freshEyesReview, wordsReview] = await parallel([
    () => reviewDocumentWithFreshEyes(draft),
    () => reviewDocumentWords(draft),
  ])
  const freshEyes = combineReviews(freshEyesReview, wordsReview)

  phase('Polish')
  const polished = await polishDocument(draft, outline, freshEyes)

  return {
    markdown: polished.markdown,
    chars: polished.markdown.length,
    left: [...draft.left, ...polished.left],
    fresh_eyes: freshEyes,
    fresh_eyes_failed: !freshEyes.page_read,
  }
}

function draftPage() {
  return ask('draft-page', { 依頼文: request.briefPath })
}

function reviewPageWithFreshEyes(page) {
  return ask('fresh-eyes-page', { 'ページの url': page.url, 'ページが答える問い': page.question })
}

function reviewPageWords(page) {
  return ask('review-words', { 'ページの url': page.url }, { agentType: GENERAL_PURPOSE })
}

function polishPage(page, freshEyes) {
  return ask('polish-page', { 'ページの url': page.url, '初見レビューの結果': freshEyesAsText(freshEyes) })
}

function gatherFacts() {
  return parallel(sections.map(section => () => (givenFacts[section.id] ? Promise.resolve(givenFacts[section.id]) : gatherSectionFacts(section))))
}

async function gatherSectionFacts(section) {
  const gathered = await ask('gather-facts', {
    節: section.title,
    何の文書か: request.brief,
    '調べてよい場所': sourcesText,
    '確かめること': toBullets(section.needs || [section.decide]),
    '今の文書のこの部分': section.from && sectionsUnderHeadings(section.from),
  }, { label: `gather-facts:${section.id}` })
  return gathered.facts
}

function outlineWithFacts(facts) {
  return sections.map((section, index) => `### ${section.title}
- この節で決めること: ${section.decide}
- 表の形: ${section.shape}
- 使ってよい事実:
${toBullets((facts[index] || []).filter(fact => !fact.startsWith('未確認')))}`).join('\n\n')
}

function draftDocument(outline) {
  return ask('draft-document', {
    何の文書か: request.brief,
    型: typeFile,
    '共通の前提': request.context,
    '字数の上限': `${charLimit} 字`,
    '今の文書': currentDocument,
    '節ごとの骨組みと、使ってよい事実': outline,
  })
}

function reviewDocumentWithFreshEyes(draft) {
  return ask('fresh-eyes-document', {
    'この文書の読み手': request.brief,
    文書: draft.markdown,
    '節ごとの問い': sections.map(section => `- ${section.title}: ${section.decide}`).join('\n'),
  })
}

function reviewDocumentWords(draft) {
  return ask('review-words', { 文書: draft.markdown })
}

function polishDocument(draft, outline, freshEyes) {
  return ask('polish-document', {
    何の文書か: request.brief,
    型: typeFile,
    '字数の上限': `${charLimit} 字`,
    '今の下書き': draft.markdown,
    '初見レビューの結果': freshEyesAsText(freshEyes),
    '節ごとの骨組みと、使ってよい事実': outline,
  })
}

function ask(role, values, extraOptions = {}) {
  const { phase: phaseName, schema, model, agentType } = ROLES[role]
  return agent(promptFor(role, values), withModel({ ...(agentType && { agentType }), label: role, phase: phaseName, schema, ...extraOptions }, model))
}

function promptFor(role, values) {
  return `${PROMPTS}/${role}.md を読み、そのとおりにする。

今回の値:
${valuesAsText(values)}`
}

function valuesAsText(values) {
  return Object.entries(values)
    .filter(([, value]) => value)
    .map(([name, value]) => (String(value).includes('\n') ? `- ${name}:\n---\n${value}\n---` : `- ${name}: ${value}`))
    .join('\n')
}

function withModel(options, model) {
  return models[model] ? { ...options, model: models[model] } : options
}

function combineReviews(freshEyesReview, wordsReview) {
  const freshEyesRead = wasRead(freshEyesReview)
  const wordsRead = wasRead(wordsReview)
  return {
    page_read: freshEyesRead && wordsRead,
    sections: freshEyesRead ? freshEyesReview.sections : [],
    stops: [...(freshEyesRead ? freshEyesReview.stops : []), ...(wordsRead ? wordsReview.words.map(wordToStop) : [])],
  }
}

function wasRead(review) {
  return Boolean(review) && review.page_read !== false
}

function wordToStop(word) {
  return { kind: 'word', quote: word.quote, why: `${word.why}（普通の呼び名: ${word.usual}）` }
}

function freshEyesAsText(freshEyes) {
  if (!freshEyes.page_read && !freshEyes.stops.length) return '読めなかった（指摘は無い。止まった所が無かったのではない）'
  return `初めて読んだ人の結果:
${freshEyes.sections.map(section => `- ${section.title}: ${section.can_answer ? '答えられた' : '答えられない'}（${section.answer}）`).join('\n')}
止まった所:
${freshEyes.stops.map(stop => `- [${stop.kind}]「${stop.quote}」: ${stop.why}`).join('\n') || '- 無し'}`
}

function failedChecks(pageCheckStdout) {
  return pageCheckStdout.split('\n').filter(line => line.startsWith('ng'))
}

function toBullets(items) {
  return items.map(item => `- ${item}`).join('\n') || '- 無し'
}

function sectionsUnderHeadings(headings) {
  const lines = currentDocument.split('\n')
  return headings.map(heading => {
    const start = lines.findIndex(line => line.startsWith(heading))
    if (start < 0) return ''
    const depth = lines[start].match(/^#+/)[0].length
    const end = lines.findIndex((line, index) => index > start && /^#+ /.test(line) && line.match(/^#+/)[0].length <= depth)
    return lines.slice(start, end < 0 ? undefined : end).join('\n')
  }).filter(Boolean).join('\n\n')
}

const request = args || {}
const models = { read: 'haiku', ...request.models }
const sections = request.sections || []
const givenFacts = request.facts || {}
const currentDocument = request.current || ''
const charLimit = request.maxChars || 8000
const sourcesText = (request.sources || ['作業ディレクトリ']).join('、')
const typeFile = request.type && `~/.claude/skills/writing-rules/types/${request.type}.md`
const PROMPTS = '~/.claude/skills/write-doc/prompts'
const GENERAL_PURPOSE = 'general-purpose'

const stringList = { type: 'array', items: { type: 'string' } }
const FACTS_SCHEMA = { type: 'object', properties: { facts: stringList }, required: ['facts'] }
const DOCUMENT_SCHEMA = { type: 'object', properties: { markdown: { type: 'string' }, left: stringList }, required: ['markdown', 'left'] }
const FRESH_EYES_SCHEMA = {
  type: 'object',
  properties: {
    sections: { type: 'array', items: { type: 'object', properties: {
      title: { type: 'string' }, can_answer: { type: 'boolean' }, answer: { type: 'string' },
    }, required: ['title', 'can_answer', 'answer'] } },
    stops: { type: 'array', items: { type: 'object', properties: { kind: { type: 'string', enum: ['stop', 'noise', 'flow', 'shape'] }, quote: { type: 'string' }, why: { type: 'string' } }, required: ['kind', 'quote', 'why'] } },
  },
  required: ['sections', 'stops'],
}
const PAGE_FRESH_EYES_SCHEMA = {
  ...FRESH_EYES_SCHEMA,
  properties: { page_read: { type: 'boolean' }, ...FRESH_EYES_SCHEMA.properties },
  required: ['page_read', ...FRESH_EYES_SCHEMA.required],
}
const WORDS_SCHEMA = {
  type: 'object',
  properties: {
    page_read: { type: 'boolean' },
    words: { type: 'array', items: { type: 'object', properties: { quote: { type: 'string' }, usual: { type: 'string' }, why: { type: 'string' } }, required: ['quote', 'usual', 'why'] } },
  },
  required: ['page_read', 'words'],
}
const PAGE_SCHEMA = { type: 'object', properties: { url: { type: 'string' }, question: { type: 'string' }, conclusion: { type: 'string' } }, required: ['url', 'question', 'conclusion'] }
const POLISHED_PAGE_SCHEMA = {
  type: 'object',
  properties: { url: { type: 'string' }, left: stringList, page_check_stdout: { type: 'string' } },
  required: ['url', 'left', 'page_check_stdout'],
}

const ROLES = {
  'draft-page': { phase: 'Draft', schema: PAGE_SCHEMA, model: 'write', agentType: GENERAL_PURPOSE },
  'fresh-eyes-page': { phase: 'Fresh Eyes', schema: PAGE_FRESH_EYES_SCHEMA, model: 'read', agentType: GENERAL_PURPOSE },
  'polish-page': { phase: 'Polish', schema: POLISHED_PAGE_SCHEMA, model: 'revise', agentType: GENERAL_PURPOSE },
  'gather-facts': { phase: 'Gather', schema: FACTS_SCHEMA, model: 'facts' },
  'draft-document': { phase: 'Draft', schema: DOCUMENT_SCHEMA, model: 'write' },
  'fresh-eyes-document': { phase: 'Fresh Eyes', schema: FRESH_EYES_SCHEMA, model: 'read' },
  'review-words': { phase: 'Fresh Eyes', schema: WORDS_SCHEMA, model: 'read' },
  'polish-document': { phase: 'Polish', schema: DOCUMENT_SCHEMA, model: 'revise' },
}

return request.type === 'research' ? writeResearchPage() : writeDocument()
