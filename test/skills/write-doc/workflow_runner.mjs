import { readFileSync } from 'node:fs'

const [file, scenario] = process.argv.slice(2)
const source = readFileSync(file, 'utf8').replace('export const meta', 'const meta')
const AsyncFunction = Object.getPrototypeOf(async () => {}).constructor

const PAGE_URL = 'https://example.test/artifact/abc'
const prompts = {}
const schemas = {}
const answers = {
  '調べて書く': { url: PAGE_URL, question: '何を選ぶか', conclusion: 'Aを選ぶ' },
  '読む': scenario === 'unreadable' || scenario === 'only_read_failed'
    ? { page_read: false, sections: [], stops: [] }
    : { page_read: true, sections: [{ title: '中心の問い', can_answer: true, answer: 'A' }], stops: scenario === 'only_words_failed' ? [{ kind: 'stop', quote: '止まった所', why: '分からない' }] : [] },
  '言葉': scenario === 'unreadable' || scenario === 'only_words_failed'
    ? { page_read: false, words: [] }
    : { page_read: true, words: [{ quote: '指紋', usual: 'ハッシュ値', why: '別の物に読める' }] },
  '直す': { url: PAGE_URL, left: [], page_check_stdout: 'ok  x' },
}

const agent = async (prompt, opts) => {
  prompts[opts.label] = prompt
  schemas[opts.label] = opts.schema
  return answers[opts.label]
}

const run = new AsyncFunction('args', 'agent', 'phase', 'parallel', source)
const result = await run({ type: 'research', briefPath: '/tmp/brief.md' }, agent, () => {}, async fns => Promise.all(fns.map(f => f())))
process.stdout.write(JSON.stringify({ prompts, schemas, result }))
