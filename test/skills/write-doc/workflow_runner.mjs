import { readFileSync } from 'node:fs'

const [file, scenario] = process.argv.slice(2)
const source = readFileSync(file, 'utf8').replace('export const meta', 'const meta')
const AsyncFunction = Object.getPrototypeOf(async () => {}).constructor

const PAGE_URL = 'https://example.test/artifact/abc'
const prompts = {}
const answers = {
  '調べて書く': { url: PAGE_URL, question: '何を選ぶか', conclusion: 'Aを選ぶ' },
  '読む': scenario === 'unreadable'
    ? { page_read: false, sections: [], stops: [] }
    : { page_read: true, sections: [{ title: '中心の問い', can_answer: true, answer: 'A' }], stops: [] },
  '直す': { url: PAGE_URL, left: [], page_check_stdout: 'ok  x' },
}

const agent = async (prompt, opts) => {
  prompts[opts.label] = prompt
  return answers[opts.label]
}

const run = new AsyncFunction('args', 'agent', 'phase', 'parallel', source)
const result = await run({ type: 'research', briefPath: '/tmp/brief.md' }, agent, () => {}, async fns => Promise.all(fns.map(f => f())))
process.stdout.write(JSON.stringify({ prompts, result }))
