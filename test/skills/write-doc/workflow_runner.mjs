import { readFileSync } from 'node:fs'
import { dirname } from 'node:path'

const [file, scenario] = process.argv.slice(2)
const AsyncFunction = Object.getPrototypeOf(async () => {}).constructor

const PAGE_URL = 'https://example.test/artifact/abc'
const WORD = { quote: '指紋', usual: 'ハッシュ値', why: '別の物に読める' }
const STOP = { kind: 'stop', quote: '止まった所', why: '分からない' }
const SECTIONS = [
  { id: 'A', title: '問題', decide: '困りごとを言う', shape: '文', needs: ['今の挙動'] },
  { id: 'B', title: '案', decide: '案を言う', shape: '表', needs: ['案の違い'] },
]
const FACTS = { A: ['事実A'], B: ['事実B'] }

const prompts = {}
const schemas = {}
const phases = []

const failed = (...names) => names.some(name => scenario.includes(name))

const answers = {
  'draft-page': () => ({ url: PAGE_URL, question: '何を選ぶか', conclusion: 'Aを選ぶ' }),
  'fresh-eyes-page': () => (failed('null_stops') ? null : {
    page_read: !failed('unreadable', 'only_read_failed'),
    sections: failed('unreadable', 'only_read_failed') ? [] : [{ title: '中心の問い', can_answer: true, answer: 'A' }],
    stops: scenario === 'only_words_failed' ? [STOP] : [],
  }),
  'fresh-eyes-document': () => (failed('null_stops') ? null : { sections: [{ title: '問題', can_answer: true, answer: 'A' }], stops: [STOP] }),
  'review-words': () => (failed('null_words') ? null : {
    page_read: !failed('unreadable', 'only_words_failed'),
    words: failed('unreadable', 'only_words_failed') ? [] : [WORD],
  }),
  'polish-page': () => ({ url: PAGE_URL, left: [], page_check_stdout: 'ok  x\nng  y' }),
  'gather-facts': () => ({ facts: ['集めた事実'] }),
  'draft-document': () => ({ markdown: '# 下書き', left: ['下書きの残り'] }),
  'polish-document': () => ({ markdown: '# 直した', left: ['直しの残り'] }),
  writeOnePager: () => ({ path: '/tmp/one.md' }),
}

const run = async (name, args) => {
  const source = readFileSync(`${dirname(file)}/${name}.js`, 'utf8').replace('export const meta', 'const meta')
  const agent = async (prompt, options) => {
    const label = options.label.split(':')[0]
    prompts[label] = prompt
    schemas[label] = options.schema
    return answers[label]()
  }
  const execute = new AsyncFunction('args', 'agent', 'phase', 'parallel', 'workflow', source)
  return execute(args, agent, name => phases.push(name), async functions => Promise.all(functions.map(fn => fn())), run)
}

const requests = {
  research: ['write-doc', { type: 'research', briefPath: '/tmp/brief.md' }],
  document: ['write-doc', { brief: '議題', type: 'agenda', sections: SECTIONS }],
  documentWithFacts: ['write-doc', { brief: '議題', type: 'agenda', sections: SECTIONS, facts: FACTS }],
  pr: ['pr', { repo: '/r/repo', base: 'main', facts: { ...FACTS, C: ['c'], D: ['d'] } }],
}
const kind = scenario.startsWith('document_with_facts') ? 'documentWithFacts' : scenario.startsWith('document') ? 'document' : scenario.startsWith('pr') ? 'pr' : 'research'
const [name, args] = requests[kind]
const result = await run(name, args)
process.stdout.write(JSON.stringify({ prompts, schemas, phases, result }))
