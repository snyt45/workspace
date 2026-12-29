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
    return turndown;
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
    const rows = Array.from(table.querySelectorAll("tr")).filter((row) => this.#tableOf(row) === table)
      .map((row) => Array.from(row.children).map((cell) => this.#cell(cell, turndown)));
    const width = Math.max(0, ...rows.map((row) => row.length));
    if (width === 0) return "";
    const line = (row) => `| ${Array.from({ length: width }, (_, index) => row[index] ?? "").join(" | ")} |`;
    const [head, ...body] = rows;
    const lines = [line(head), line(Array(width).fill("---")), ...body.map(line)];
    const caption = Array.from(table.children).find((child) => child.nodeName === "CAPTION")?.textContent.trim();
    return `\n\n${caption ? `${caption}\n\n` : ""}${lines.join("\n")}\n\n`;
  }

  #hasMergedCells(table) {
    return Array.from(table.querySelectorAll("[colspan], [rowspan]"))
      .some((cell) => ["colspan", "rowspan"].some((name) => cell.hasAttribute(name) && cell.getAttribute(name) !== "1"));
  }

  #cell(cell, turndown) {
    return turndown.turndown(cell).trim().replace(/\s*\n\s*/g, " ").replace(/\|/g, "\\|");
  }

  #tableOf(node) {
    let parent = node.parentNode;
    while (parent && parent.nodeName !== "TABLE") parent = parent.parentNode;
    return parent;
  }
}
