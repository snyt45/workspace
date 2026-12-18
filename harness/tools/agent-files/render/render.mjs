// 使い方: node render.mjs <comark の Markdown> <題> <CSS>
// comark-ui の部品と Mermaid で描き、CSS を中に入れた、外のファイルを読まない1枚の HTML を stdout に出す。
// 図は Mermaid だけ（comark-ui が手元で描く）。diagrams は有効にしない（Kroki に元の文を送らない）
import { readFileSync } from "node:fs";
import { createHtmlRenderer } from "@comark/html";
import comarkUi from "comark-ui/html";

const [markdownPath, title, cssPath] = process.argv.slice(2);
if (!markdownPath || !title || !cssPath) {
  console.error("usage: render.mjs <markdown> <title> <css>");
  process.exit(1);
}

const escapeHtml = (text) => text.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
const body = await createHtmlRenderer(comarkUi())(readFileSync(markdownPath, "utf8"));
process.stdout.write(
  `<!doctype html>\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n` +
    `<title>${escapeHtml(title)}</title>\n<style>${readFileSync(cssPath, "utf8")}</style>\n<main>${body}</main>\n`,
);
