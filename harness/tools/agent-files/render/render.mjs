// 使い方: node render.mjs <comark の Markdown> <題> <CSS>
// comark-ui の部品と Mermaid で描き、CSS を中に入れた、外のファイルを読まない1枚の HTML を stdout に出す。
// 描く時に外へ通信しない。図は Mermaid だけ（comark-ui が手元で描く）で、diagrams は有効にしない（Kroki に元の文を送らない）
import { readFileSync } from "node:fs";
import { createHtmlRenderer } from "@comark/html";
import comarkUi from "comark-ui/html";

const [markdownPath, title, cssPath] = process.argv.slice(2);
if (!markdownPath || !title || !cssPath) {
  console.error("usage: render.mjs <markdown> <title> <css>");
  process.exit(1);
}

// 理由: chips はリンク先のドメインを Google・GitHub・unavatar へ、icon は名前を Iconify へ送って画像を取りに行く
const OFFLINE = { chips: false, icon: { fetch: false } };
// 理由: Markdown に書かれた外の画像や動画は部品の設定で止まらないので、開いたブラウザにも外を読ませない
const READ_NOTHING_OUTSIDE =
  "default-src 'none'; img-src data: blob:; media-src data: blob:; font-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'";
const escapeHtml = (text) => text.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
const body = await createHtmlRenderer(comarkUi(OFFLINE))(readFileSync(markdownPath, "utf8"));
process.stdout.write(
  `<!doctype html>\n<meta charset="utf-8">\n<meta http-equiv="Content-Security-Policy" content="${READ_NOTHING_OUTSIDE}">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n` +
    `<title>${escapeHtml(title)}</title>\n<style>${readFileSync(cssPath, "utf8")}</style>\n<main>${body}</main>\n`,
);
