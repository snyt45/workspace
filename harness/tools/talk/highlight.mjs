const LANGUAGES = new Map(Object.entries({
  ruby: "ruby", rb: "ruby", erb: "erb", javascript: "javascript", js: "javascript", mjs: "javascript", cjs: "javascript", typescript: "typescript", ts: "typescript",
  tsx: "tsx", json: "json", yaml: "yaml", yml: "yaml", sh: "shellscript", bash: "shellscript", zsh: "shellscript", sql: "sql",
  html: "html", css: "css", diff: "diff", lua: "lua", terraform: "terraform", tf: "terraform",
}));
const PREFIX = "--code-";
const PLAIN = `var(${PREFIX}foreground)`;

const INSIDE_TAG = /(?:[^>"']|"[^"]*"|'[^']*')*/.source;
// 理由: コメント、中身が文字になる要素、ほかのタグの属性の中に書かれた <pre><code> は文字なので、先にまとめて読み飛ばす
const PIECE = new RegExp([
  /<!--[\s\S]*?(?:-->|$)/.source,
  `<(?<raw>script|style|textarea|title|xmp|iframe|noscript|noembed|noframes)\\b${INSIDE_TAG}>[\\s\\S]*?(?:</\\k<raw>\\s*>|$)`,
  `(?<open><pre\\b${INSIDE_TAG}><code\\b(?<attributes>${INSIDE_TAG})>)(?<content>(?:(?!</code\\s*>)[\\s\\S])*)(?<close></code\\s*>\\s*</pre\\s*>)`,
  `<[a-z]${INSIDE_TAG}>`,
].join("|"), "gi");
const CLASS = /(?:^|\s)class\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/i;
const REAL_TAG = /<[a-z!/?]/i;

export const escape = (text) => text.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

export class Highlighter {
  #modules;
  #core;

  constructor(modules) {
    this.#modules = modules;
  }

  async lines(code, name) {
    const language = typeof name === "string" ? LANGUAGES.get(name.toLowerCase()) : undefined;
    if (!language) return null;
    const core = await this.#load(language);
    const lines = core.codeToTokensBase(code, { lang: language, theme: "css-variables" });
    return lines.map((tokens) => tokens.map(({ content, color }) =>
      color === PLAIN || !content.trim() ? escape(content) : `<span style="color:${color}">${escape(content)}</span>`,
    ).join(""));
  }

  async spans(code, name) {
    const lines = await this.lines(code, name);
    return lines ? lines.join("\n") : "";
  }

  async fragment(html) {
    const pieces = [];
    let end = 0;
    for (const match of html.matchAll(PIECE)) {
      const spans = await this.#block(match.groups);
      if (!spans) continue;
      const { open, close } = match.groups;
      pieces.push(html.slice(end, match.index), open, spans, close);
      end = match.index + match[0].length;
    }
    return [...pieces, html.slice(end)].join("");
  }

  async #block({ attributes, content }) {
    // 理由: 本物のタグがある中身は、手で色や太字を付けた物なので触らない
    if (content === undefined || REAL_TAG.test(content)) return "";
    const classes = CLASS.exec(attributes)?.slice(1).find((value) => value !== undefined) ?? "";
    const name = classes.split(/\s+/).find((value) => value.startsWith("language-"))?.slice("language-".length);
    if (!name) return "";
    // 理由: ; の無い参照や &#151; も、ブラウザと同じ文字に戻さないと、色を付けた後に表示が変わる
    const { decodeHTML } = await import(`${this.#modules}/entities/dist/decode.js`);
    return this.spans(decodeHTML(content.replace(/\r\n?/g, "\n")), name);
  }

  // 理由: shiki の読み込みは重いので、色を付けるコードがある時だけ、使う言語だけを読む
  async #load(language) {
    this.#core ??= this.#create();
    const core = await this.#core;
    await core.loadLanguage(import(`${this.#modules}/@shikijs/langs/dist/${language}.mjs`));
    return core;
  }

  async #create() {
    const { createHighlighterCore, createCssVariablesTheme } = await import(`${this.#modules}/shiki/dist/core.mjs`);
    const { createOnigurumaEngine } = await import(`${this.#modules}/shiki/dist/engine-oniguruma.mjs`);
    return createHighlighterCore({
      themes: [createCssVariablesTheme({ variablePrefix: PREFIX, fontStyle: false })],
      engine: createOnigurumaEngine(import(`${this.#modules}/shiki/dist/wasm.mjs`)),
    });
  }
}
