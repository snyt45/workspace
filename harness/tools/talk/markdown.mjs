import { createInterface } from "node:readline";
import { pathToFileURL } from "node:url";
import { Highlighter } from "./highlight.mjs";
import { MarkdownWriter } from "./to_markdown.mjs";
import { PartError, Parts } from "./parts.mjs";

let plainRenderer = null;

export async function markdownToHtml(markdown, modules) {
  if (!plainRenderer) {
    const { createMarkdownExit } = await import(`${modules}/markdown-exit/dist/index.js`);
    plainRenderer = createMarkdownExit({ html: false });
  }
  return plainRenderer.renderAsync(markdown);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await main();
}

async function main() {
  const modules = process.argv[2];
  const { createMarkdownExit, Token } = await import(`${modules}/markdown-exit/dist/index.js`);

  const PLACE_HEADER = "場所";
  const highlighter = new Highlighter(modules);
  const markdownExit = createMarkdownExit({ html: false, highlight: (code, name) => highlighter.spans(code, name) });
  markdownExit.renderer.rules.talk_place_table = (tokens, index) => `<div data-talk-places="${tokens[index].meta}"></div>`;

  const input = createInterface({ input: process.stdin, crlfDelay: Infinity });
  const lines = input[Symbol.asyncIterator]();
  const { markdown, html, source, evidence = [], tables = false } = JSON.parse((await lines.next()).value);
  const ask = async (message) => {
    process.stdout.write(`${JSON.stringify(message)}\n`);
    const reply = await lines.next();
    if (reply.done) process.exit(1);
    return JSON.parse(reply.value);
  };
  const env = {};
  try {
    const tokens = markdownExit.parse(markdown, env);
    const tableEvidence = tables ? await placeTables(tokens, env, ask) : [];
    const coloredEvidence = await Promise.all([...evidence, ...tableEvidence].map(({ code, name }) => highlighter.lines(code, name)));
    const bodyHtml = await new Parts(modules, highlighter).apply(html, ask);

    process.stdout.write(`${JSON.stringify({
      markdown: await markdownExit.renderer.renderAsync(tokens, markdownExit.options, env),
      html: await highlighter.fragment(bodyHtml),
      source: await new MarkdownWriter(modules).convert(source),
      evidence: coloredEvidence,
    })}\n`);
  } catch (error) {
    if (!(error instanceof PartError)) throw error;
    process.stdout.write(`${JSON.stringify({ error: error.message })}\n`);
  }

  async function placeTables(tokens, env, ask) {
    const found = findPlaceTables(tokens, env);
    const reply = await ask({ ask: "tables", tables: found.map(({ rows }) => ({ rows: rows.map((cells) => ({ cells })) })) });
    const { tables = [], evidence = [] } = reply;
    applyPlaceTables(tokens, found, tables);
    return evidence;
  }

  function findPlaceTables(tokens, env) {
    const found = [];
    for (let index = 0; index < tokens.length; index += 1) {
      if (tokens[index].type !== "table_open") continue;
      const end = nextTableClose(tokens, index);
      const table = readTable(tokens, index, end, env);
      if (table) found.push(table);
      index = end;
    }
    return found;
  }

  function nextTableClose(tokens, start) {
    for (let index = start + 1; index < tokens.length; index += 1) {
      if (tokens[index].type === "table_close") return index;
    }
    return tokens.length - 1;
  }

  function readTable(tokens, start, end, env) {
    const header = [];
    const rows = [];
    let inHead = false;
    let current = null;
    for (let index = start + 1; index < end; index += 1) {
      const token = tokens[index];
      if (token.type === "thead_open") inHead = true;
      else if (token.type === "thead_close") inHead = false;
      else if (token.type === "tr_open") current = [];
      else if (token.type === "th_open" || token.type === "td_open") {
        current.push(readCell(tokens[index + 1], env));
        index += 2;
      } else if (token.type === "tr_close") {
        if (inHead) header.push(...current);
        else rows.push(current);
      }
    }
    if (header.length === 0 || header[0].text !== PLACE_HEADER) return null;
    return { start, end, rows };
  }

  function readCell(inline, env) {
    const children = inline?.children ?? [];
    return {
      text: markdownExit.renderer.renderInlineAsText(children, markdownExit.options, env).trim(),
      html: markdownExit.renderer.renderInline(children, markdownExit.options, env).trim(),
    };
  }

  function applyPlaceTables(tokens, found, transforms) {
    const edits = [];
    found.forEach((table, tableIndex) => {
      if (!transforms[tableIndex]) return;
      const marker = new Token("talk_place_table", "div", 0);
      marker.meta = String(tableIndex);
      edits.push({ start: table.start, end: table.end, marker });
    });
    edits.sort((left, right) => right.start - left.start)
      .forEach(({ start, end, marker }) => tokens.splice(start, end - start + 1, marker));
  }
}
