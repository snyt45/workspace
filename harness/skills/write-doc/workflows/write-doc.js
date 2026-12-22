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
  const freshEyes = await readPage(page)

  phase('Polish')
  const polished = await polishPage(page, freshEyes)

  const findings = countFindings(freshEyes, polished)

  return {
    url: polished.url,
    question: page.question,
    conclusion: page.conclusion,
    left: [...polished.left, ...findings.left],
    findings: findings.counts,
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
  const freshEyes = await readDocument(draft)

  phase('Polish')
  const polished = await polishDocument(draft, outline, freshEyes)
  if (!polished.markdown) throw new Error(`直し役が文書を返しませんでした（下書き: ${draft.file}）: ${polished.left.join(' / ')}`)

  const findings = countFindings(freshEyes, polished)

  return {
    markdown: polished.markdown,
    chars: polished.markdown.length,
    left: [...draft.left, ...polished.left, ...findings.left],
    findings: findings.counts,
    fresh_eyes: freshEyes,
    fresh_eyes_failed: !freshEyes.page_read,
  }
}

function draftPage() {
  return ask('draft-page', { 依頼文: request.briefPath })
}

function readPage(page) {
  return readReviews({ 'ページのファイル': page.file, 'ページが答える問い': page.question })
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

function readDocument(draft) {
  return readReviews({
    '文書のファイル': draft.file,
    'この文書の読み手': request.brief,
    '節ごとの問い': sections.map(section => `- ${section.title}: ${section.decide}`).join('\n'),
  })
}

async function readReviews(values) {
  const input = JSON.stringify({ ...values, モデル: models.read })
  for (let attempt = 0; attempt < 2; attempt++) {
    const reply = await ask('run-readers', { 入力: input })
    const reviews = parseReviews(reply?.stdout)
    if (reviews) return combineReviews(reviews.fresh_eyes, reviews.words)
  }
  return combineReviews(null, null)
}

function parseReviews(stdout) {
  try {
    const reviews = JSON.parse(stdout)
    const count = (reviews.fresh_eyes?.stops.length || 0) + (reviews.words?.words.length || 0)
    return reviews.tool === 'read_reviews' && reviews.count === count ? reviews : null
  } catch {
    return null
  }
}

function countFindings(freshEyes, polished) {
  const fixed = new Set(polished.fixed || [])
  const reasons = new Map((polished.unfixed || []).map(item => [item.number, item.reason]))
  const unaccounted = []
  const left = []
  freshEyes.stops.forEach((stop, index) => {
    const number = index + 1
    if (reasons.has(number)) return left.push(`指摘${number}「${stop.quote}」: ${reasons.get(number)}`)
    if (fixed.has(number)) return
    unaccounted.push(number)
    left.push(`指摘${number}「${stop.quote}」: 直したとも直さないとも返っていない（${stop.why}）`)
  })
  return { left, counts: { total: freshEyes.stops.length, fixed: freshEyes.stops.length - left.length, unfixed: left.length - unaccounted.length, unaccounted } }
}

function polishDocument(draft, outline, freshEyes) {
  return ask('polish-document', {
    何の文書か: request.brief,
    型: typeFile,
    '字数の上限': `${charLimit} 字`,
    '今の下書きのファイル': draft.file,
    '初見レビューの結果': freshEyesAsText(freshEyes),
    '節ごとの骨組みと、使ってよい事実': outline,
  })
}

function ask(role, values, extraOptions = {}) {
  const { phase: phaseName, schema, model, agentType } = ROLES[role]
  return agent(promptFor(role, values), withModel({ ...(agentType && { agentType }), label: role, phase: phaseName, schema, ...extraOptions }, model))
}

function promptFor(role, values) {
  return `${ROLE_PREFACE}

${PROMPTS}/${role}.md を読み、そのとおりにする。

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
${freshEyes.stops.map((stop, index) => `${index + 1}. [${stop.kind}]「${stop.quote}」: ${stop.why}`).join('\n') || '- 無し'}`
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
const ROLE_PREFACE = '会話の依頼は、この流れとしてもう動いています。あなたはその中の1役で、下の指示をこなすことが依頼を進めることです。依頼にある流れの起動と返り値の受け渡しは、起動した側がします。'

const stringList = { type: 'array', items: { type: 'string' } }
const numberList = { type: 'array', items: { type: 'integer' } }
const unfixedList = { type: 'array', items: { type: 'object', properties: { number: { type: 'integer' }, reason: { type: 'string' } }, required: ['number', 'reason'] } }
const FACTS_SCHEMA = { type: 'object', properties: { facts: stringList }, required: ['facts'] }
const DRAFT_SCHEMA = { type: 'object', properties: { file: { type: 'string' }, left: stringList }, required: ['file', 'left'] }
const POLISHED_DOCUMENT_SCHEMA = {
  type: 'object',
  properties: { markdown: { type: 'string' }, left: stringList, fixed: numberList, unfixed: unfixedList },
  required: ['markdown', 'left', 'fixed', 'unfixed'],
}
const READERS_SCHEMA = { type: 'object', properties: { stdout: { type: 'string' } }, required: ['stdout'] }
const PAGE_SCHEMA = { type: 'object', properties: { url: { type: 'string' }, question: { type: 'string' }, conclusion: { type: 'string' }, file: { type: 'string' } }, required: ['url', 'question', 'conclusion', 'file'] }
const POLISHED_PAGE_SCHEMA = {
  type: 'object',
  properties: { url: { type: 'string' }, left: stringList, fixed: numberList, unfixed: unfixedList, page_check_stdout: { type: 'string' } },
  required: ['url', 'left', 'fixed', 'unfixed', 'page_check_stdout'],
}

const ROLES = {
  'draft-page': { phase: 'Draft', schema: PAGE_SCHEMA, model: 'write', agentType: GENERAL_PURPOSE },
  'run-readers': { phase: 'Fresh Eyes', schema: READERS_SCHEMA, model: 'read', agentType: GENERAL_PURPOSE },
  'polish-page': { phase: 'Polish', schema: POLISHED_PAGE_SCHEMA, model: 'revise', agentType: GENERAL_PURPOSE },
  'gather-facts': { phase: 'Gather', schema: FACTS_SCHEMA, model: 'facts' },
  'draft-document': { phase: 'Draft', schema: DRAFT_SCHEMA, model: 'write' },
  'polish-document': { phase: 'Polish', schema: POLISHED_DOCUMENT_SCHEMA, model: 'revise' },
}

return request.type === 'research' ? writeResearchPage() : writeDocument()
