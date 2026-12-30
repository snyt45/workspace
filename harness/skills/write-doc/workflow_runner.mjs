import { readFileSync } from 'node:fs'
import { dirname } from 'node:path'

const [file, scenario] = process.argv.slice(2)
const AsyncFunction = Object.getPrototypeOf(async () => {}).constructor

const PAGE_URL = 'https://example.test/artifact/abc'
const ORDER = { kind: 'order', quote: '後ろの答え', why: '答えが後ろにある' }
const STOP = { kind: 'stop', quote: '止まった所', why: '分からない' }
const SECTIONS = [
  { id: 'A', title: '問題', decide: '困りごとを言う', shape: '文', needs: ['今の挙動'] },
  { id: 'B', title: '案', decide: '案を言う', shape: '表', needs: ['案の違い'] },
]
const FACTS = { A: ['事実A'], B: ['事実B'] }

const prompts = {}
const calls = {}
const schemas = {}
const models = {}
const phases = []

const failed = (...names) => names.some(name => scenario.includes(name))

const findings = () => {
  const stops = scenario.startsWith('document') ? 2 : 1
  if (failed('partly_fixed')) return { fixed: [1], unfixed: [{ number: 2, reason: '的外れ' }] }
  if (failed('dropped')) return { fixed: [1], unfixed: [] }
  return { fixed: Array.from({ length: stops }, (_, i) => i + 1), unfixed: [] }
}
const answered = (title, quote) => ({ title, answer: quote && `${title}の答え`, quote, missing: quote ? '' : `${title}に要る事実` })
const QUESTIONS = scenario.startsWith('document') ? [answered('問題', '問題の引用'), answered('案', '')] : [answered('中心の問い', '結論の引用')]
const replied = (number, result, reason = '') => ({ number, result, reason })
const replies = () => {
  if (failed('question_unfixed')) return [replied(1, '直さなかった', '材料に無い'), replied(2, '直した')]
  if (failed('question_silent')) return [replied(2, '直した')]
  if (failed('question_unquoted')) return [replied(1, '合っていた'), replied(2, '合っていた')]
  return QUESTIONS.map((question, index) => replied(index + 1, question.quote ? '合っていた' : '直した'))
}
const readReviews = () => {
  if (failed('null_runner')) return null
  const fresh = failed('unreadable', 'only_read_failed') ? null : {
    page_read: true,
    sections: failed('question_skipped') ? QUESTIONS.slice(1)
      : failed('question_guessed') ? [{ ...QUESTIONS[0], quote: '', missing: '' }, QUESTIONS[1]]
      : QUESTIONS,
    stops: scenario.startsWith('document') || scenario === 'only_examples_order_failed' ? [STOP] : [],
  }
  const examplesOrder = failed('unreadable', 'only_examples_order_failed') ? null : { page_read: true, findings: [ORDER] }
  const count = (fresh?.stops.length || 0) + (examplesOrder?.findings.length || 0)
  if (failed('broken_runner')) return { stdout: '読み手の代わりに別の仕事をした' }
  const reply = { tool: 'read_reviews', count, fresh_eyes: fresh, examples_order: examplesOrder, errors: [] }
  if (failed('wrong_count')) reply.count = count + 1
  if (failed('wrong_tool')) reply.tool = 'other'
  return { stdout: JSON.stringify(reply) }
}

const answers = {
'draft-page': () => ({ url: PAGE_URL, question: '何を選ぶか', conclusion: 'Aを選ぶ', file: '/tmp/page.html' }),
'run-readers': readReviews,
'polish-page': () => ({ url: PAGE_URL, left: [], ...findings(), answers: replies(), page_check_stdout: 'ok  x\nng  y' }),
  'gather-facts': () => ({ facts: ['集めた事実'] }),
  'draft-document': () => ({ file: '/tmp/draft.md', left: ['下書きの残り'] }),
  'polish-document': () => ({ markdown: failed('empty_polish') ? '' : '# 直した', left: ['直しの残り'], ...findings(), answers: replies(), lint_stdout: failed('lint_left') ? 'draft.md:3: 前置きと締めの決まり文句「結論から言うと」: 消して、用件から書く' : '' }),
  writeOnePager: () => ({ path: '/tmp/one.md' }),
}

const run = async (name, args) => {
  const source = readFileSync(`${dirname(file)}/${name}.js`, 'utf8').replace('export const meta', 'const meta')
  const agent = async (prompt, options) => {
    const label = options.label.split(':')[0]
    prompts[label] = prompt
    calls[label] = (calls[label] || 0) + 1
    schemas[label] = options.schema
    models[label] = options.model
    return answers[label]()
  }
  const execute = new AsyncFunction('args', 'agent', 'phase', 'parallel', 'workflow', source)
  return execute(args, agent, name => phases.push(name), async functions => Promise.all(functions.map(fn => fn())), run)
}

const requests = {
  research: ['write-doc', { type: 'research', briefPath: '/tmp/brief.md' }],
  document: ['write-doc', { brief: '議題', type: 'agenda', sections: SECTIONS }],
  documentWithFacts: ['write-doc', { brief: '議題', type: 'agenda', sections: SECTIONS, facts: FACTS }],
  documentWithModel: ['write-doc', { brief: '議題', type: 'agenda', sections: SECTIONS, models: { read: 'sonnet' } }],
  documentWithRepo: ['write-doc', { brief: '議題', type: 'agenda', sections: SECTIONS, repo: '/r/repo' }],
  pr: ['pr', { repo: '/r/repo', base: 'main', facts: { ...FACTS, C: ['c'], D: ['d'] } }],
}
const kind = scenario.startsWith('document_with_facts') ? 'documentWithFacts' : scenario === 'document_with_model' ? 'documentWithModel' : scenario.startsWith('document_with_repo') ? 'documentWithRepo' : scenario.startsWith('document') ? 'document' : scenario.startsWith('pr') ? 'pr' : 'research'
const [name, args] = requests[kind]
const result = await run(name, args)
process.stdout.write(JSON.stringify({ prompts, schemas, models, calls, phases, result }))
