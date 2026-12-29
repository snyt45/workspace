import { json } from "node:stream/consumers";
import { Highlighter } from "./highlight.mjs";
import { MarkdownWriter } from "./to_markdown.mjs";
const modules = process.argv[2];
const { createMarkdownExit } = await import(`${modules}/markdown-exit/dist/index.js`);

const highlighter = new Highlighter(modules);
const markdownExit = createMarkdownExit({ html: false, highlight: (code, name) => highlighter.spans(code, name) });
const { markdown, html, source } = await json(process.stdin);

process.stdout.write(JSON.stringify({
  markdown: await markdownExit.renderAsync(markdown),
  html: await highlighter.fragment(html),
  source: await new MarkdownWriter(modules).convert(source),
}));
