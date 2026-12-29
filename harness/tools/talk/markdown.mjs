import { createInterface } from "node:readline";
import { pathToFileURL } from "node:url";
import { Highlighter } from "./highlight.mjs";
import { MarkdownWriter } from "./to_markdown.mjs";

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
  markdownExit.renderer.rules.talk_place_row = (tokens, index) => `<tr data-talk-place="${tokens[index].meta}"></tr>`;

  const input = createInterface({ input: process.stdin, crlfDelay: Infinity });
  const lines = input[Symbol.asyncIterator]();
  const { markdown, html, source, evidence = [], tables = false } = JSON.parse((await lines.next()).value);
  const env = {};
  const tokens = markdownExit.parse(markdown, env);
  const tableEvidence = tables ? await placeTables(tokens, env, lines) : [];
  const coloredEvidence = await Promise.all([...evidence, ...tableEvidence].map(({ code, name }) => highlighter.lines(code, name)));

  process.stdout.write(JSON.stringify({
    markdown: await markdownExit.renderer.renderAsync(tokens, markdownExit.options, env),
    html: await highlighter.fragment(html),
    source: await new MarkdownWriter(modules).convert(source),
    evidence: coloredEvidence,
  }));

  async function placeTables(tokens, env, lines) {
    const found = findPlaceTables(tokens, env);
    process.stdout.write(`${JSON.stringify({ tables: found.map(({ columns, rows }) => ({ columns, rows: rows.map((cells) => ({ cells })) })) })}\n`);
    const reply = await lines.next();
    if (reply.done) process.exit(1);
    const { tables = [], evidence = [] } = JSON.parse(reply.value);
    applyPlaceRows(tokens, found, tables);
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
    const ranges = [];
    let inHead = false;
    let headStart = null;
    let head = null;
    let current = null;
    for (let index = start + 1; index < end; index += 1) {
      const token = tokens[index];
      if (token.type === "thead_open") {
        inHead = true;
        headStart = index;
      } else if (token.type === "thead_close") {
        inHead = false;
        head = { start: headStart, end: index };
      } else if (token.type === "tr_open") current = { start: index, end: index, cells: [] };
      else if (token.type === "th_open" || token.type === "td_open") {
        current.cells.push(readCell(tokens[index + 1], env));
        index += 2;
      } else if (token.type === "tr_close") {
        current.end = index;
        if (inHead) header.push(...current.cells);
        else {
          rows.push(current.cells);
          ranges.push({ start: current.start, end: current.end });
        }
      }
    }
    if (header.length === 0 || header[0].text !== PLACE_HEADER) return null;
    return { start, head, columns: header.length, rows, ranges };
  }

  function readCell(inline, env) {
    const children = inline?.children ?? [];
    return {
      text: markdownExit.renderer.renderInlineAsText(children, markdownExit.options, env).trim(),
      html: markdownExit.renderer.renderInline(children, markdownExit.options, env).trim(),
    };
  }

  function applyPlaceRows(tokens, found, transforms) {
    const edits = [];
    found.forEach((table, tableIndex) => {
      if (!transforms[tableIndex]) return;
      tokens[table.start].attrJoin("class", "talk-place-table");
      if (table.head) edits.push({ ...table.head, marker: null });
      table.ranges.forEach((range, rowIndex) => {
        const marker = new Token("talk_place_row", "tr", 0);
        marker.meta = `${tableIndex}-${rowIndex}`;
        edits.push({ ...range, marker });
      });
    });
    edits.sort((left, right) => right.start - left.start)
      .forEach(({ start, end, marker }) => tokens.splice(start, end - start + 1, ...(marker ? [marker] : [])));
  }
}
