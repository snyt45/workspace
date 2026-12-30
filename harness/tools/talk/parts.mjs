import { captionOf, hasClass, locationText, tableOf } from "./dom.mjs";
import { escape } from "./highlight.mjs";

const PART_TAG = /<(table|p|div|section|aside|details)\b[^>]*\bclass\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/gi;
const BAR_SCALE = 72;
const NUMBER = /^(\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?|\.\d+)(?![\d.,])/;

export class PartError extends Error {}

const textOf = (node) => (node?.textContent ?? "").trim();

function hasParts(html) {
  for (const match of html.matchAll(PART_TAG)) {
    const tag = match[1].toLowerCase();
    const classes = (match[2] ?? match[3] ?? match[4] ?? "").split(/\s+/);
    const wanted = tag === "table" ? ["bars"] : tag === "details" ? ["code"] : ["conclusion", "warn"];
    if (classes.some((name) => wanted.includes(name))) return true;
  }
  return false;
}

function cellsOf(row) {
  return Array.from(row.children).filter((cell) => cell.nodeName === "TH" || cell.nodeName === "TD");
}

function parseNumber(text) {
  const match = NUMBER.exec(text);
  if (!match) return null;
  const unit = text.slice(match[0].length).trim();
  if (/\d/.test(unit)) return null;
  const number = Number(match[1].replace(/,/g, ""));
  if (!Number.isFinite(number) || number < 0) return null;
  return { number, unit };
}

export class Parts {
  #modules;
  #highlighter;

  constructor(modules, highlighter) {
    this.#modules = modules;
    this.#highlighter = highlighter;
  }

  async apply(html, ask) {
    if (!html || !hasParts(html)) return html;
    const { createRequire } = await import("node:module");
    const load = createRequire(`${this.#modules}/`);
    const domino = load("@mixmark-io/domino");
    const document = domino.createDocument(`<html><head></head><body>${html}</body></html>`);
    this.#replaceBars(document);
    await this.#fillCode(document, ask);
    return document.body.innerHTML;
  }

  #replaceBars(document) {
    const tables = Array.from(document.querySelectorAll("table")).filter((table) => hasClass(table, "bars"));
    for (const table of tables) {
      const holder = document.createElement("div");
      holder.innerHTML = this.#barsHtml(table);
      table.parentNode.replaceChild(holder.firstChild, table);
    }
  }

  #barsHtml(table) {
    const good = table.getAttribute("data-good");
    if (good !== "less" && good !== "more") {
      throw new PartError(`class が bars の表には data-good="less" か data-good="more" を書いてください（${captionOf(table) || "題なし"}）`);
    }
    const rows = Array.from(table.querySelectorAll("tr")).filter((row) => tableOf(row) === table);
    const header = rows[0] && cellsOf(rows[0]).every((cell) => cell.nodeName === "TH") ? rows[0] : null;
    const dataRows = header ? rows.slice(1) : rows;
    const parsed = dataRows.map((row) => this.#readBarRow(row));
    this.#checkUnits(parsed);
    const max = Math.max(0, ...parsed.flatMap((row) => [row.before.number, row.after.number]));
    const legend = this.#legend(header);
    const body = parsed.map((row) => this.#barRowHtml(row, good, max)).join("");
    return `<div class="talk-bars">${this.#barsHead(table, legend)}<div class="talk-bars-rows">${body}</div></div>`;
  }

  #readBarRow(row) {
    const cells = cellsOf(row);
    const label = textOf(cells[0]);
    const read = (cell) => {
      const written = textOf(cell);
      const parsed = parseNumber(written);
      if (!parsed) throw new PartError(`class が bars の表の数を読めません: 「${written}」`);
      return { ...parsed, written };
    };
    return { label, before: read(cells[1]), after: read(cells[2]) };
  }

  #checkUnits(parsed) {
    const units = [...new Set(parsed.flatMap((row) => [row.before.unit, row.after.unit]))];
    if (units.length <= 1) return;
    const shown = units.map((unit) => unit || "単位なし").join("、");
    throw new PartError(`class が bars の表の単位がそろっていません: ${shown}`);
  }

  #legend(header) {
    const cells = header ? cellsOf(header) : [];
    const before = textOf(cells[1]) || "前";
    const after = textOf(cells[2]) || "後";
    return `<div class="talk-bars-legend" aria-hidden="true">` +
      `<span><i class="talk-swatch talk-swatch-before"></i>${escape(before)}</span>` +
      `<span><i class="talk-swatch talk-swatch-after"></i>${escape(after)}</span></div>`;
  }

  #barsHead(table, legend) {
    const caption = captionOf(table);
    const title = caption ? `<div class="talk-bars-title">${escape(caption)}</div>` : "";
    return `<div class="talk-bars-head">${title}${legend}</div>`;
  }

  #barRowHtml(row, good, max) {
    const worse = good === "less" ? row.after.number > row.before.number : row.after.number < row.before.number;
    return `<div class="talk-bars-row"><div class="talk-bars-label">${escape(row.label)}</div>` +
      `<div class="talk-bars-lines">${this.#barLine(row.before, max, "talk-bars-before", false)}` +
      `${this.#barLine(row.after, max, `talk-bars-after${worse ? " talk-bars-worse" : ""}`, true, worse)}</div></div>`;
  }

  #barLine(value, max, barClass, after, worse = false) {
    const width = (max > 0 ? (value.number / max) * BAR_SCALE : 0).toFixed(1);
    const valueClass = after ? ` talk-bars-val-after${worse ? " talk-bars-val-worse" : ""}` : "";
    return `<div class="talk-bars-line"><span class="talk-bars-bar ${barClass}" style="width:${width}%"></span>` +
      `<span class="talk-bars-val${valueClass}" style="left:calc(${width}% + 8px)">${escape(value.written)}</span></div>`;
  }

  async #fillCode(document, ask) {
    const all = Array.from(document.querySelectorAll("details")).filter((details) => hasClass(details, "code"));
    all.forEach((details) => details.removeAttribute("open"));
    const lookups = all.filter((details) => !details.querySelector("pre"));
    if (lookups.length === 0) return;
    const reply = await ask({ ask: "code_places", places: lookups.map(locationText) });
    const highlighted = await Promise.all(reply.parts.map((group) =>
      Promise.all(group.map(({ code, language }) => this.#highlighter.lines(code, language)))));
    const html = await ask({ ask: "code_html", parts: highlighted });
    lookups.forEach((details, index) => this.#fillDetails(document, details, html.html[index]));
  }

  #fillDetails(document, details, bodyHtml) {
    const summary = Array.from(details.childNodes).find((node) => node.nodeName === "SUMMARY");
    while (details.firstChild) details.removeChild(details.firstChild);
    if (summary) details.appendChild(summary);
    const holder = document.createElement("div");
    holder.innerHTML = bodyHtml;
    for (const child of Array.from(holder.childNodes)) details.appendChild(child);
  }
}
