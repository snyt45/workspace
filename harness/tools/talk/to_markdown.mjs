import { captionOf, hasClass, locationText, tableOf } from "./dom.mjs";

const EMBEDDED_DATA = /^\s*data:|url\(\s*["']?\s*data:/i;
const UNWRITTEN = "script, style, template, noscript";
const PICTURE = "img, svg, canvas";

export class MarkdownWriter {
  #modules;

  constructor(modules) {
    this.#modules = modules;
  }

  async convert(html) {
    if (!html) return "";
    const { createRequire } = await import("node:module");
    const load = createRequire(`${this.#modules}/`);
    const document = load("@mixmark-io/domino").createDocument(html);
    this.#replaceWhatTurndownDrops(document);
    return this.#turndown(load).turndown(document.body).trim();
  }

  #replaceWhatTurndownDrops(document) {
    for (const node of document.querySelectorAll(UNWRITTEN)) node.parentNode.removeChild(node);
    for (const node of document.querySelectorAll(PICTURE)) {
      node.parentNode?.replaceChild(document.createTextNode(this.#description(node)), node);
    }
    for (const node of document.querySelectorAll("*")) this.#removeEmbeddedData(node);
    for (const node of document.querySelectorAll("pre br")) node.parentNode.replaceChild(document.createTextNode("\n"), node);
  }

  #removeEmbeddedData(node) {
    for (const { name, value } of Array.from(node.attributes)) {
      if (EMBEDDED_DATA.test(value)) node.removeAttribute(name);
    }
  }

  #description(node) {
    const title = Array.from(node.childNodes).find((child) => child.nodeName.toLowerCase() === "title");
    const written = [node.getAttribute("alt"), node.getAttribute("aria-label"), title?.textContent, node.getAttribute("title")];
    return written.map((text) => text?.replace(/\s+/g, " ").trim()).find(Boolean) ?? "（図）";
  }

  #turndown(load) {
    const Turndown = load("turndown");
    const turndown = new Turndown({
      headingStyle: "atx",
      hr: "---",
      bulletListMarker: "-",
      codeBlockStyle: "fenced",
      blankReplacement: (content, node) => (node.isBlock ? "\n\n" : ""),
    });
    const escape = turndown.escape.bind(turndown);
    turndown.escape = (text) => escape(text).replace(/(?<=[A-Za-z0-9])\\_(?=[A-Za-z0-9])/g, "_");
    turndown.use(load("turndown-plugin-gfm").gfm);
    turndown.addRule("codeBlock", { filter: "pre", replacement: (content, node) => this.#fence(node) });
    turndown.addRule("listItem", { filter: "li", replacement: (content, node) => this.#item(content, node) });
    turndown.addRule("table", { filter: "table", replacement: (content, node) => this.#table(node, turndown) });
    turndown.addRule("details", {
      filter: "details",
      replacement: (content, node) => this.#details(node, turndown),
    });
    return turndown;
  }

  #details(details, turndown) {
    const body = hasClass(details, "code")
      ? this.#codeDetails(details, turndown)
      : turndown.turndown(details.innerHTML).trim();
    return `\n\n<details>\n\n${body}\n\n</details>\n\n`;
  }

  #codeDetails(details, turndown) {
    const summary = Array.from(details.children).find((child) => child.nodeName === "SUMMARY");
    const summaryText = summary?.textContent.replace(/\s+/g, " ").trim() ?? "";
    const rest = Array.from(details.childNodes).filter((node) => node.nodeName !== "SUMMARY");
    const markdownOf = (node) => {
      if (node.nodeType === 3) return node.textContent.trim();
      if (node.nodeName === "PRE") return this.#fence(node).trim();
      return turndown.turndown(node.outerHTML).trim();
    };
    const content = rest.some((node) => node.nodeName === "PRE" || node.querySelector?.("pre"))
      ? rest.map(markdownOf)
      : [locationText(details)];
    return [summaryText, ...content].filter(Boolean).join("\n\n");
  }

  #fence(pre) {
    const code = pre.textContent.replace(/\n$/, "");
    const classes = `${pre.querySelector("code")?.getAttribute("class") ?? ""} ${pre.getAttribute("class") ?? ""}`;
    const language = classes.match(/(?:^|\s)language-(\S+)/)?.[1] ?? "";
    const longest = Math.max(2, ...(code.match(/`+/g) ?? []).map((run) => run.length));
    const fence = "`".repeat(longest + 1);
    return `\n\n${fence}${language}\n${code}\n${fence}\n\n`;
  }

  #item(content, item) {
    const list = item.parentNode;
    const number = (parseInt(list.getAttribute("start"), 10) || 1) + Array.from(list.children).indexOf(item);
    const marker = list.nodeName === "OL" ? `${number}. ` : "- ";
    const body = content.trim().replace(/^(\[[ x]\]) +/, "$1 ").replace(/\n/g, `\n${" ".repeat(marker.length)}`);
    return `${marker}${body}${item.nextSibling ? "\n" : ""}`;
  }

  #table(table, turndown) {
    if (this.#hasMergedCells(table)) return `\n\n${table.outerHTML}\n\n`;
    const rows = Array.from(table.querySelectorAll("tr")).filter((row) => tableOf(row) === table)
      .map((row) => Array.from(row.children).map((cell) => this.#cell(cell, turndown)));
    const width = Math.max(0, ...rows.map((row) => row.length));
    if (width === 0) return "";
    const line = (row) => `| ${Array.from({ length: width }, (_, index) => row[index] ?? "").join(" | ")} |`;
    const [head, ...body] = rows;
    const lines = [line(head), line(Array(width).fill("---")), ...body.map(line)];
    const caption = captionOf(table);
    return `\n\n${caption ? `${caption}\n\n` : ""}${lines.join("\n")}\n\n`;
  }

  #hasMergedCells(table) {
    return Array.from(table.querySelectorAll("[colspan], [rowspan]"))
      .some((cell) => ["colspan", "rowspan"].some((name) => cell.hasAttribute(name) && cell.getAttribute(name) !== "1"));
  }

  #cell(cell, turndown) {
    return turndown.turndown(cell).trim().replace(/\s*\n\s*/g, " ").replace(/\|/g, "\\|");
  }
}
