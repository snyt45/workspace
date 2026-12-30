export const meta = {
  name: 'write-doc',
  description: '合意した骨組みか依頼文から、全体を 1 体で書き、初見レビューで読み、直す',
  whenToUse: '外に出す文書（Notion の資料、PR の説明、議題）を骨組みの合意のあとに書くとき。調べ物のページは type research で、brief_check を通した依頼文を渡す（入口は write-doc スキル）',
  phases: [
    { title: 'Gather', detail: '節ごとに、needs だけをコードで確かめる（args.facts にある節は飛ばす。research には無い）' },
    { title: 'Draft', detail: '文書全体を 1 体が、事実だけで、字数の上限の中で書く（research は、依頼文から 1 体が調べて Artifact に書く）' },
    { title: 'Fresh Eyes', detail: '会話を見ていない読み手が、下書きだけを読む。実例と順番を見る読み手も並べて走らせる' },
    { title: 'Polish', detail: '止まった所と、実例と順番の指摘を事実だけで直し、上限の中に収める（research は、直した後に公開したページへ page_check を当て、ng は返り値に入れる。止めない）' },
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

  return {
    url: polished.url,
    question: page.question,
    conclusion: page.conclusion,
    ...reviewOutcome(freshEyes, polished),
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

  return {
    markdown: polished.markdown,
    chars: polished.markdown.length,
    ...reviewOutcome(freshEyes, polished, draft.left),
    lint: polished.lint_stdout,
  }
}

function reviewOutcome(freshEyes, polished, earlierLeft = []) {
  const findings = countFindings(freshEyes, polished)
  return {
    left: [...earlierLeft, ...polished.left, ...findings.left, ...questionsLeft(freshEyes, polished)],
    findings: findings.counts,
    fresh_eyes: freshEyes,
    fresh_eyes_failed: !freshEyes.page_read,
  }
}

function draftPage() {
  return ask('draft-page', { 依頼文: request.briefPath })
}

function readPage(page) {
  return readReviews({ 'ページのファイル': page.file, 'ページが答える問い': page.question }, ['中心の問い'])
}

function polishPage(page, freshEyes) {
  return ask('polish-page', { 'ページの url': page.url, 'ページが答える問い': page.question, 'ページの結論': page.conclusion, '初見レビューの結果': freshEyesAsText(freshEyes) })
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
  }, sections.map(section => section.title))
}

async function readReviews(values, questions) {
  const input = JSON.stringify({ ...values, モデル: models.read })
  for (let attempt = 0; attempt < 2; attempt++) {
    const reply = await ask('run-readers', { 入力: input })
    const reviews = parseReviews(reply?.stdout)
    if (reviews) return combineReviews(reviews.fresh_eyes, reviews.examples_order, questions)
  }
  return combineReviews(null, null)
}

function parseReviews(stdout) {
  try {
    const reviews = JSON.parse(stdout)
    const count = (reviews.fresh_eyes?.stops.length || 0) + (reviews.examples_order?.findings.length || 0)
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

function questionsLeft(freshEyes, polished) {
  const replies = new Map((polished.answers || []).map(reply => [reply.number, reply]))
  return freshEyes.sections.flatMap((section, index) => {
    const number = index + 1
    const reply = replies.get(number)
    const question = `問い${number}「${section.title}」`
    if (reply?.result === '直さなかった') return [`${question}: ${reply.reason}`]
    if (reply?.result === '直した' || (reply?.result === '合っていた' && section.quote)) return []
    return [`${question}: 確かめられなかった（読み手の答え: ${answerAsText(section)}）`]
  })
}

function polishDocument(draft, outline, freshEyes) {
  return ask('polish-document', {
    何の文書か: request.brief,
    型: typeFile,
    '型の名前': request.type,
    'リポジトリの場所': request.repo,
    '字数の上限': `${charLimit} 字`,
    '今の下書きのファイル': draft.file,
    '初見レビューの結果': freshEyesAsText(freshEyes),
    '節ごとの骨組みと、使ってよい事実': outline,
  })
}

function polishedSchema(ownProperties) {
  const properties = { ...ownProperties, left: stringList, fixed: numberList, unfixed: unfixedList, answers: answerList }
  return { type: 'object', properties, required: Object.keys(properties) }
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

function combineReviews(freshEyesReview, examplesOrderReview, questions) {
  return {
    page_read: Boolean(freshEyesReview && examplesOrderReview),
    sections: freshEyesReview ? answersInOrder(questions, freshEyesReview.sections) : [],
    stops: [...(freshEyesReview?.stops || []), ...(examplesOrderReview?.findings || [])],
  }
}

function answersInOrder(questions, answers) {
  return questions.map(title => answers.find(answer => answer.title === title) || { title, answer: '', quote: '', missing: '読み手が答えを返さなかった' })
}

function freshEyesAsText(freshEyes) {
  if (!freshEyes.page_read && !freshEyes.stops.length && !freshEyes.sections.length) return '読めなかった（指摘は無い。止まった所が無かったのではない）'
  return `初めて読んだ人の結果:
問いへの答え:
${freshEyes.sections.map((section, index) => `問い${index + 1}. ${section.title}: ${answerAsText(section)}`).join('\n') || '- 無し'}
止まった所:
${freshEyes.stops.map((stop, index) => `${index + 1}. [${stop.kind}]「${stop.quote}」: ${stop.why}`).join('\n') || '- 無し'}`
}

function answerAsText(section) {
  if (section.quote) return `${section.answer}（引用「${section.quote}」）`
  const notes = [section.answer && `答え: ${section.answer}`, section.missing && `答えるには: ${section.missing}`].filter(Boolean)
  return `引用なし（${notes.join('。')}）`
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
const answerList = { type: 'array', items: { type: 'object', properties: { number: { type: 'integer' }, result: { type: 'string', enum: ['合っていた', '直した', '直さなかった'] }, reason: { type: 'string' } }, required: ['number', 'result', 'reason'] } }
const FACTS_SCHEMA = { type: 'object', properties: { facts: stringList }, required: ['facts'] }
const DRAFT_SCHEMA = { type: 'object', properties: { file: { type: 'string' }, left: stringList }, required: ['file', 'left'] }
const POLISHED_DOCUMENT_SCHEMA = polishedSchema({ markdown: { type: 'string' }, lint_stdout: { type: 'string' } })
const READERS_SCHEMA = { type: 'object', properties: { stdout: { type: 'string' } }, required: ['stdout'] }
const PAGE_SCHEMA = { type: 'object', properties: { url: { type: 'string' }, question: { type: 'string' }, conclusion: { type: 'string' }, file: { type: 'string' } }, required: ['url', 'question', 'conclusion', 'file'] }
const POLISHED_PAGE_SCHEMA = polishedSchema({ url: { type: 'string' }, page_check_stdout: { type: 'string' } })

const ROLES = {
  'draft-page': { phase: 'Draft', schema: PAGE_SCHEMA, model: 'write', agentType: GENERAL_PURPOSE },
  'run-readers': { phase: 'Fresh Eyes', schema: READERS_SCHEMA, model: 'read', agentType: GENERAL_PURPOSE },
  'polish-page': { phase: 'Polish', schema: POLISHED_PAGE_SCHEMA, model: 'revise', agentType: GENERAL_PURPOSE },
  'gather-facts': { phase: 'Gather', schema: FACTS_SCHEMA, model: 'facts' },
  'draft-document': { phase: 'Draft', schema: DRAFT_SCHEMA, model: 'write' },
  'polish-document': { phase: 'Polish', schema: POLISHED_DOCUMENT_SCHEMA, model: 'revise' },
}

return request.type === 'research' ? writeResearchPage() : writeDocument()
