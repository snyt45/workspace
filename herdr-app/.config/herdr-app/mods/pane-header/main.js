// Pane header: herdr-nvim's header (Preview/Source button) plus the folder's git
// branch ("~/.dotfiles · main"). One file: herdr-nvim-header's main.js, pane-base.js and the
// few helpers of path.js (macOS only), joined, and the branch added after the folder.
// herdr gives `panes()[i].branch` for the pane's live folder, so no git is run here.
// To go back: set the layout's header mod to "herdr-nvim-header" again.

import { View, div, svg, image } from "gpui-kit";
import { h_flex } from "gpui-base";
import { appHome, exec, panes, props, readTextFile, run, shared, spaces, terminals, theme, watchFolder, home, layout } from "herdr";

const bin = () => `${appHome()}/mods/herdr-nvim/bin/herdr-nvim`;
const canonical = (p) => p;
const key = (p) => p;
const same = (a, b) => a === b;
const dirname = (path) => { const cut = path.lastIndexOf("/"); return cut < 1 ? "/" : path.slice(0, cut); };
const basename = (path) => (path === "/" ? path : path.slice(path.lastIndexOf("/") + 1));

// A pane's header, for layouts that frame their panes:
//   { "tab": "active", "pane": { "header": { "content": { "mod": "pane" } } } }
// Shows the program's icon (the app's program table), the agent's name or
// the terminal's title, the folder, and the agent's status; buttons split, zoom and close
// this pane. Props from the app: { pane, terminal }. Click: focus the pane.


// Match the first visible tab frame, including the active child of a stack.
function paneFrame(node) {
  if (!node || node.hidden) return null;
  if (node.content?.tab && node.content.pane) return node.content.pane;
  let children = node.children ?? [];
  if (node.type === "stack") {
    const visible = children.filter(child => !child.hidden);
    children = [visible.find(child => child.id === node.active) ?? visible[0]];
  }
  for (const child of children) {
    const frame = paneFrame(child);
    if (frame) return frame;
  }
  return null;
}

function icon(p, size, color) {
  if (!p?.icon) return null;
  return p.tint ? svg(p.icon).size(size).flex_none().text_color(color) : image(p.icon).w(size).h(size).flex_none();
}

// Long names keep their tail ("…/staff-rbac-cancancan"); the tooltip has all of it.
const BRANCH_MAX = 28;
function shortBranch(b) {
  return b.length > BRANCH_MAX ? "…" + b.slice(-(BRANCH_MAX - 1)) : b;
}

// herdr's `branch` is null on a detached HEAD, before it has looked, and outside git.
// For those panes only, ask git (branch, else short commit ID), once per folder per 10 s.
// `branch` stays herdr's: it follows cd and focus on its own.
const DETACHED_TTL_MS = 10000;
const detached = new Map(); // cwd -> { at, id, busy }
function detachedId(cwd, cx) {
  if (!cwd) return null;
  const e = detached.get(cwd) ?? { at: 0, id: null, busy: false };
  detached.set(cwd, e);
  if (!e.busy && Date.now() - e.at > DETACHED_TTL_MS) {
    e.busy = true;
    cx.spawn(async (cx) => {
      const out = await exec("sh", ["-c", 'git -C "$1" symbolic-ref --short -q HEAD || git -C "$1" rev-parse --short HEAD', "sh", cwd]).catch(() => null);
      e.id = out?.code === 0 ? out.stdout.trim() || null : null;
      e.at = Date.now();
      e.busy = false;
      cx.notify();
    });
  }
  return e.id;
}

// 選んでいるペインの見出しの両端に置く金の鋲（4×4 ドットを 2px で描いた 8px。テーマ themes/dungeon.json の小物）。
// 鋲の分の余白はどのペインにも取っておき、選び替えで名前の位置が動かないようにする
const RIVET = "mods/pane-header/rivet-gold.svg";
const RIVET_SIZE = 8;
const RIVET_INSET = 4;                          // 見出しの端から鋲まで
const PAD_X = RIVET_INSET + RIVET_SIZE + 4;     // 見出しの左右の余白
const HEADER_HEIGHT = 32;                       // layout に高さが無いとき

// 鋲は整数の px に置く（半端な px だとドットがにじむ）
const rivet = (side, height) => image(RIVET).size(RIVET_SIZE).absolute()
  .top(Math.round((height - RIVET_SIZE) / 2))[side](RIVET_INSET);

function folder(cwd) {
  if (!cwd) return "";
  const h = home();
  return cwd === h ? "~" : cwd.startsWith(h + "/") ? "~" + cwd.slice(h.length) : cwd;
}

class Pane extends View {
  init() { this.hovered = false; }

  me() {
    return panes().find((p) => p.pane === props()?.pane);
  }

  button(t, id, icon, command, args) {
    return div()
      .id(id)
      .p(3)
      .rounded(4)
      .text_color(t.dim)
      .hover((s) => s.bg(t.hover).text_color(t.foreground))
      .on_click((_e, cx) => {
        cx.stop_propagation();
        run(command, args);
      })
      .child(svg(`mods/pane/${icon}.svg`).size(14));
  }

  render(cx) {
    const t = theme();
    const p = this.me();
    if (!p) return div();
    const name = p.name || ((p.program?.agent || p.program?.shell) && p.program.name) || p.title || p.program?.name || "shell";
    const pic = icon(p.program, 14, t.dim);
    const st = p.status;
    const pane = p.pane;
    const branch = p.branch || (p.terminal ? detachedId(p.cwd, cx) : null);
    const header = paneFrame(layout())?.header;
    const bottom = header?.position === "bottom";
    const height = header?.height ?? HEADER_HEIGHT;
    return h_flex()
      .id(`pane-head-${pane}`)
      .relative()
      .size_full()
      .px(PAD_X)
      .gap(8)
      .items_center()
      .bg(t.background)
      .when(bottom, el => el.border_t(1))
      .when(!bottom, el => el.border_b(1))
      .border_color(t.border)
      .text_size(12)
      .on_hover((hovered, cx) => { this.hovered = hovered; cx.notify(); })
      .on_click(() => run("pane.focus", { pane }))
      .when(p.focused, (el) => el.child(rivet("left", height)).child(rivet("right", height)))
      .when(Boolean(pic), (el) => el.child(pic))
      .child(div().flex_none().truncate().max_w(260).font_medium().text_color(t.foreground).child(name))
      .child(div().min_w(0).truncate().text_color(t.dim).child(folder(p.cwd)))
      .when(Boolean(branch), el => el.child(div().id(`ph-br-${pane}`).flex_none().max_w(260).truncate().text_color(t.dim)
        .tooltip(branch).child(`· ${shortBranch(branch)}`)))
      .child(div().flex_1())
      .when(st === "working", el => el.child(svg("mods/workspace-chrome/spinner.svg").size(12).flex_none().text_color(t.working).spin(900)))
      .when(st === "blocked", el => el.child(div().flex_none().px(6).h(18).flex().items_center().rounded(5).bg(t.blocked + "26").text_size(10.5).font_semibold().text_color(t.blocked).child("Needs you")))
      .when(st === "done", el => el.child(div().size(7).flex_none().rounded(4).bg(t.done)))
      .when(this.hovered, el => el
        .child(this.button(t, `ph-r-${pane}`, "split-right", "pane.split", { direction: "right", pane }))
        .child(this.button(t, `ph-d-${pane}`, "split-down", "pane.split", { direction: "down", pane }))
        .child(this.button(t, `ph-z-${pane}`, p.zoomed ? "unzoom" : "zoom", "pane.zoom", { pane }))
        .child(this.button(t, `ph-x-${pane}`, "close", "pane.close", { pane })));
  }
}

// herdr-nvim's pane header: the app's own pane header (pane-base.js, the
// shipped `mods/pane/main.js` as install found it; a mod can't import
// another mod's files) with one button on the tab's nvim and its preview:
// - on herdr-nvim's nvim pane, while nvim's file is markdown, an image or an
//   SVG: Preview (the file rendered in nvim's place);
// - on the preview pane: Source (nvim back as it was); for an
//   image or an SVG it reads "nvim", there being no source to show.
// Every other pane's header is the shipped one, unchanged.
//
// nvim's file comes from what the tab's nvim tells the tree (`app-current`'s
// `watch` file, lua/herdr-nvim/app.lua `write_state`), watched for changes.
//
// The button only asks herdr-nvim's controller for the swap
// (`herdr-nvim.swap:<tab>:<file>`, mods/herdr-nvim sync.js `startSwap`).


const KINDS = {
  md: "markdown", markdown: "markdown", mdx: "markdown",
  png: "image", jpg: "image", jpeg: "image", gif: "image", webp: "image", bmp: "image", ico: "image", svg: "image",
};
const kindOf = (path) => KINDS[/\.([^./]+)$/.exec(path ?? "")?.[1]?.toLowerCase()] ?? null;

// How long a failed first look waits before asking again.
const RETRY_MS = 2000;

class Header extends Pane {
  init() {
    super.init();
    this.file = null; // nvim's file, on herdr-nvim's nvim pane
    this.watching = null;
  }

  // The view is gone: its watch loop ends.
  async close(cx) {
    this.closed = true;
    await super.close?.(cx);
  }

  // What this pane is to herdr-nvim: {role: "nvim", tab} (the tab's nvim),
  // {role: "preview", tab, file}, or null.
  role() {
    const { pane, terminal } = props() ?? {};
    if (terminal) {
      const tab = terminals().find((t) => t.address === terminal)?.labels?.["herdr-nvim.sidebar"];
      return tab ? { role: "nvim", tab, terminal } : null;
    }
    const p = panes().find((x) => x.pane === pane);
    if (p?.terminal !== null || p?.mod !== "herdr-nvim") return null;
    return { role: "preview", tab: p.tab, file: (shared("herdr-nvim.previews") ?? {})[p.tab] ?? null };
  }

  // The preview's header names its file, as nvim's does.
  // (The shipped header's `me()`, if this app's version still has one: the
  // install copies whatever it ships as pane-base.js.)
  me() {
    const p = typeof super.me === "function" ? super.me() : null;
    const r = p && this.role();
    return r?.role === "preview" && r.file ? { ...p, title: `Preview · ${basename(r.file)}` } : p;
  }

  ctxOf(r) {
    const space = spaces().find((s) => s.tabs.some((t) => t.id === r.tab))?.id;
    return JSON.stringify({ space, tab: r.tab, terminal: r.terminal ?? null });
  }

  // nvim's file, followed: the first look asks `app-current` where the tab's
  // nvim writes it, then the header watches that file. A first look that
  // fails (nvim just starting, a slow moment) is tried again a little later.
  follow(r, cx) {
    if (this.watching) return;
    this.watching = "starting";
    cx.spawn(async (cx) => {
      const out = await exec(bin(), ["app-current", "--ctx", this.ctxOf(r)]).catch(() => null);
      let at = null;
      try { at = out?.code === 0 ? JSON.parse(out.stdout) : null; } catch {}
      this.file = canonical(at?.file ?? null);
      cx.notify();
      if (!at?.watch) {
        await cx.sleep(RETRY_MS);
        this.watching = null;
        return cx.notify();
      }
      const watch = canonical(at.watch);
      this.watching = watch;
      while (!this.closed) {
        // The folder holds every tab's file: only this tab's matters (a
        // batch naming the folder itself may be anything).
        const changed = (await watchFolder(dirname(watch))).map(canonical);
        if (this.closed) return;
        if (changed.length && !changed.some((p) => key(p).startsWith(key(watch)) || same(p, dirname(watch)))) continue;
        const text = await readTextFile(watch).catch(() => null);
        let file = null;
        try { file = canonical((text && JSON.parse(text).file) || null); } catch {}
        if (file !== this.file) { this.file = file; cx.notify(); }
      }
    });
  }

  // herdr-nvim's controller (mods/herdr-nvim sync.js `startSwap`) does the
  // swap, so it knows the tab is mid-swap: Preview names the file, Source
  // names none.
  swap(r) {
    const file = r.role === "nvim" ? this.file : "";
    run(`herdr-nvim.swap:${r.tab}:${encodeURIComponent(file ?? "")}`);
  }

  render(cx) {
    const head = super.render(cx);
    const r = this.role();
    if (r?.role === "nvim") this.follow(r, cx);
    const label =
      r?.role === "nvim" ? (kindOf(this.file) ? "Preview" : null)
      : r?.role === "preview" ? (kindOf(r.file) === "image" ? "nvim" : "Source")
      : null;
    if (!label) return head;
    const t = theme();
    // Its own slot at the right end, outside the shipped header: that one's
    // hover buttons (split, zoom, close) and its truncation never cover or
    // push away the button.
    return h_flex()
      .size_full()
      .child(div().flex_1().min_w(0).h_full().child(head))
      .child(
        h_flex()
          .flex_none()
          .h_full()
          .pr(8)
          .pl(4)
          .items_center()
          .bg(t.background)
          .border_b(1)
          .border_color(t.border)
          .child(
            div()
              .id(`hn-swap-${props()?.pane}`)
              .px(8)
              .h(20)
              .flex()
              .items_center()
              .rounded(5)
              .border_1()
              .border_color(t.border)
              .text_size(11.5)
              .font_medium()
              .text_color(t.foreground)
              .hover((s) => s.bg(t.hover))
              .on_click((_e, cx) => {
                cx.stop_propagation();
                this.swap(r);
              })
              .child(label),
          ),
      );
  }
}

export default Header;
