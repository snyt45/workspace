// 承認待ち（blocked）の作業者を画面の中央に浮かせて出す。ユーザーが押した時だけ答える。
// role "host"（layout の floating に置く。何も描かない）: blocked が1件でも出たら window を開き、0件で閉じる。
//   [画面で見る] の後は mode "tab"（shared approve.mode）: window は閉じ、隅の札（role "badge"、layout のもう1つの floating）に件数だけ出す。
//   札を押す、または見に行った作業者の承認待ちが片付く（残りがある）と中央に戻る。札の間に増えた承認待ちは件数が増えるだけ。
// role "card"（その window。一覧・読み直し・送信はすべてここ）:
//   許可の確認（kind permission で選択肢が Yes / No の2つ）だけ [許可] [断る]。
//   それ以外（質問・3択以上の確認）は「判断が要る」と [そのペインへ移る] だけ。
// 顔の絵は agent-cards の characters.json と svg を読む（選び方も agent-cards の characterOf と同じ。段階は1段階目で固定）。
// 押す直前に画面を読み直し、まだ承認待ち・コマンド全文が同じ・1番目が Yes の時だけ hc keys を送る（hc send と --force は使わない）。
import { View, div, image, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { agents, appHome, hc, readTextFile, run, props, shared, setShared, openOverlay, closeOverlay } from "herdr";

const POLL_MS = 1500;
// 見た目: 暗い土の色と、角の立った枠（ドット絵の枠のつもり）。文字は明るい生成り色で読みやすさを保つ。
const C = { frame: "#0d0805", edge: "#8a5f33", ground: "#1d130d", card: "#2c1d13", text: "#f3e6c8", dim: "#b89c76",
  gold: "#e3b341", alert: "#ff8a5c", allow: "#4d7a2e", deny: "#7a2e24", go: "#6a4a28" };

// 顔の絵。agent-cards と同じ: 役はタブ名（lead / workers…）、絵はペインの名前が characters.json の名前と同じならそれ、
// 無ければ役の中から端末の番号の文字で決める。役の無い物はプログラムのアイコン。
let CHARACTERS = [];
async function loadCharacters() {
  const text = await readTextFile(`${appHome()}/mods/agent-cards/characters.json`).catch(() => null);
  try { if (text) CHARACTERS = JSON.parse(text).characters ?? []; } catch { /* 前のまま */ }
}
function characterOf(a) {
  const role = a.tab_name === "lead" ? "lead" : /^workers\b/.test(a.tab_name ?? "") ? "worker" : null;
  if (!role) return null;
  const named = CHARACTERS.find((c) => c.name === a.pane_name);
  if (named) return named;
  const pool = CHARACTERS.filter((c) => c.role === role);
  if (!pool.length) return null;
  let h = 0;
  for (const ch of a.address) h = (h * 31 + ch.charCodeAt(0)) >>> 0;
  return pool[h % pool.length];
}
const faceOf = (a) => {
  const c = characterOf(a);
  return c ? { src: `mods/agent-cards/${c.file}-1-1.svg`, name: c.name } : { src: a.program?.icon ?? null, tint: Boolean(a.program?.tint), name: null };
};

const norm = (s) => (s ?? "").replace(/\s+/g, "");

async function hcJson(args) {
  const r = await hc([...args, "--json"]);
  if (r.code !== 0) return null;
  try { return JSON.parse(r.stdout); } catch { return null; }
}

// 確認画面の文を、説明・コマンド全文・止めた決まり・選択肢に分ける。確認画面が無ければ null。
function parseScreen(text) {
  const lines = (text ?? "").split("\n");
  let q = -1;
  lines.forEach((l, i) => { if (/Do you want to /.test(l)) q = i; });
  const clean = (l) => l.replace(/^\s*│ ?/, "").replace(/ ?│\s*$/, "").trimEnd();
  const optionsFrom = (from) => {
    const options = [];
    for (const l of lines.slice(from)) {
      const m = l.match(/^\s*(?:❯\s*)?(\d)\.\s+(.*\S)\s*$/);
      if (m) options.push({ n: Number(m[1]), label: m[2] });
      else if (options.length) break;
    }
    return options;
  };
  if (q < 0) return { cmd: "", rule: "", desc: "", options: optionsFrom(0), question: "" };
  const dashes = [];
  lines.forEach((l, i) => { if (i < q && /^\s*╌{10,}\s*$/.test(l)) dashes.push(i); });
  let cmd = "", desc = "", ruleFrom = 0;
  if (dashes.length >= 2) {
    const [a, b] = dashes.slice(-2);
    cmd = lines.slice(a + 1, b).map(clean).join("\n").trim();
    ruleFrom = b + 1;
    const above = [];
    for (let i = a - 1; i >= 0 && !/^\s*─{10,}\s*$/.test(lines[i]); i--) if (lines[i].trim()) above.unshift(lines[i].trim());
    desc = above.slice(1).join(" "); // 先頭は「Bash command」などの見出し
  }
  const rule = lines.slice(ruleFrom, q).map((l) => l.trim()).filter((l) => l && !l.startsWith("/permissions")).join(" ");
  return { cmd, rule, desc, options: optionsFrom(q + 1), question: lines[q].trim() };
}

const isYesNo = (o) => o.length === 2 && o[0].n === 1 && /^Yes/i.test(o[0].label) && /^No/i.test(o[1].label);

export default class Approve extends View {
  items = new Map();
  fetching = new Set();
  overlay = null;
  seen = new Set();

  init(_props, cx) {
    this.cx = cx;
    const role = props()?.role;
    this.role = role === "card" || role === "badge" ? role : "host";
    if (this.role === "host") { setShared("approve.mode", "center"); setShared("approve.count", 0); setShared("approve.viewing", null); }
    if (this.role !== "badge") cx.timer.every(POLL_MS, () => this.role === "host" ? this.host() : this.refresh());
    if (this.role === "card") { loadCharacters().then(() => cx.notify()); this.refresh(); }
  }

  // ---- host: 開く・閉じる・札にするだけ ----
  host() {
    const blocked = agents().filter((a) => a.status === "blocked");
    const keys = new Set(blocked.map((a) => `${a.address}@${a.since}`));
    if (shared("approve.count") !== blocked.length) setShared("approve.count", blocked.length);
    const setMode = (m) => { if (shared("approve.mode") !== m) setShared("approve.mode", m); };
    let force = false;

    if (blocked.length === 0) {
      if (this.overlay) { closeOverlay(this.overlay); this.overlay = null; }
      this.seen.clear();
      setMode("center");
      if (shared("approve.viewing")) setShared("approve.viewing", null);
      this.lastMode = "center";
      return;
    }

    if (shared("approve.mode") === "tab") {
      this.overlay = null; // カードは [画面で見る] で自分を閉じている
      const viewing = shared("approve.viewing");
      if (viewing && !blocked.some((a) => a.address === viewing)) { setMode("center"); setShared("approve.viewing", null); force = true; }
      else { this.lastMode = "tab"; return; }
    } else if (this.lastMode === "tab") force = true; // 札を押して戻った
    this.lastMode = "center";

    const fresh = [...keys].some((k) => !this.seen.has(k));
    if (!this.overlay && (fresh || force)) {
      this.overlay = openOverlay({ mod: "approve", props: { role: "card" }, kind: "window", frame: "none", key: "approve-float", width: 520 });
    }
    if (this.overlay) keys.forEach((k) => this.seen.add(k));
  }

  // ---- card ----
  refresh() {
    const blocked = agents().filter((a) => a.status === "blocked");
    const live = new Set(blocked.map((a) => a.address));
    for (const addr of [...this.items.keys()]) if (!live.has(addr)) this.items.delete(addr);
    for (const a of blocked) {
      const key = `${a.address}@${a.since}`;
      const cur = this.items.get(a.address);
      if ((cur && cur.key === key) || this.fetching.has(key)) continue;
      this.fetching.add(key);
      this.load(a, key).finally(() => { this.fetching.delete(key); this.cx.notify(); });
    }
    this.cx.notify();
  }

  async load(a, key, note = null) {
    const info = await hcJson(["get", a.address]);
    const st = info?.status;
    if (st?.state !== "blocked") { this.items.delete(a.address); return; }
    const scr = await hc(["read", "--lines", "0", a.address]);
    const p = parseScreen(scr.stdout);
    const msg = (st.msg ?? "").replace(/^approve\s+/, "");
    const yesno = st.kind === "permission" && p && isYesNo(p.options);
    this.items.set(a.address, {
      key, address: a.address,
      label: info.name ?? a.address,
      pane: a.pane,
      face: faceOf(a),
      where: [a.space_name, a.pane_name ?? a.tab_name].filter(Boolean).join(" / "),
      title: a.title ?? "",
      yesno,
      cmd: p?.cmd || (st.kind === "permission" ? msg : ""),
      desc: p?.desc ?? "",
      rule: p?.rule ?? "",
      ask: (p?.question || msg || "選択が要る質問").split("\n")[0],
      sendable: yesno && Boolean(p.cmd),
      note, busy: false,
    });
  }

  // ユーザーが押した時だけ、フロートを閉じてそのペインへ移る
  view(it) {
    setShared("approve.viewing", it.address);
    setShared("approve.mode", "tab");
    const id = props()?.overlay;
    if (id) closeOverlay(id);
    run("pane.focus", { pane: it.pane });
  }

  // 押す直前の読み直し。条件が合わない時は送らず、その行を読み直して出し直す。
  async answer(addr, allow) {
    const it = this.items.get(addr);
    if (!it || it.busy || !it.yesno) return;
    it.busy = true;
    this.cx.notify();
    const a = agents().find((x) => x.address === addr) ?? { address: addr, space_name: "", since: 0 };
    const info = await hcJson(["get", addr]);
    const scr = await hc(["read", "--lines", "0", addr]);
    const p = parseScreen(scr.stdout);
    const ok = info?.status?.state === "blocked" && info.status.kind === "permission" &&
      p && p.cmd && norm(p.cmd) === norm(it.cmd) && isYesNo(p.options);
    if (!ok) {
      await this.load(a, `${addr}@${a.since}`, "状態が変わったので送りませんでした。読み直しました");
      this.cx.notify();
      return;
    }
    await hc(["keys", addr, allow ? "1" : "esc"]);
    this.items.delete(addr);
    this.cx.notify();
  }

  render() {
    if (this.role === "host") return div();
    if (this.role === "badge") {
      const n = Number(shared("approve.count") ?? 0);
      if (shared("approve.mode") !== "tab" || n === 0) return div();
      return div().id("approve-badge").bg(C.frame).p(3).cursor_pointer().hover((st) => st.opacity(0.85))
        .on_click(() => setShared("approve.mode", "center"))
        .child(div().bg(C.edge).p(2).child(h_flex().px(10).py(4).bg(C.ground).text_size(12).font_semibold().text_color(C.gold).child(`承認待ち ${n}件`)));
    }
    const items = [...this.items.values()];
    const frameBox = (child) => div().bg(C.frame).p(3).child(div().bg(C.edge).p(2).child(div().bg(C.ground).child(child)));
    if (items.length === 0) return frameBox(div().p(14).text_size(12).text_color(C.dim).child("承認待ちはありません"));
    const btn = (id, label, bg, on, disabled) =>
      h_flex().id(id).h(30).px(14).items_center().bg(C.frame).p(2).child(
        h_flex().size_full().px(10).items_center().bg(bg).text_color(C.text).text_size(12).font_semibold()
          .when(!disabled, (el) => el.cursor_pointer().hover((st) => st.opacity(0.85)).on_click(on))
          .when(disabled, (el) => el.opacity(0.4)).child(label));
    const line = (label, text) => h_flex().gap(8).items_start().text_size(11.5).text_color(C.dim)
      .child(div().w(44).flex_none().text_color(C.gold).child(label)).child(div().flex_1().min_w(0).whitespace_normal().text_color(C.text).child(text));
    const face = (f) => div().size(44).flex_none().bg(C.frame).p(2).child(
      f.src ? (f.tint ? svg(f.src).size(40).text_color(C.text) : image(f.src).size(40)) : div().size(40));
    return frameBox(v_flex().w(520).gap(10).p(12).text_size(12).text_color(C.text)
      .child(h_flex().items_center().gap(8)
        .child(div().text_size(13).text_color(C.gold).font_semibold().child(`承認待ち ${items.length}`))
        .child(div().flex_1().h(2).bg(C.edge)))
      .children(items.map((it) =>
        h_flex().id(`card-${it.address}`).gap(10).items_start().p(10).bg(C.card).border(2).border_color(C.frame)
          .child(face(it.face))
          .child(v_flex().flex_1().min_w(0).gap(6)
            .child(h_flex().gap(8).items_center()
              .child(div().text_size(13).font_semibold().text_color(C.text).child(it.face.name ?? it.label))
              .when(it.label !== it.address || Boolean(it.face.name), (el) => el.child(div().text_size(11).text_color(C.dim).child(it.address))))
            .when(Boolean(it.where), (el) => el.child(line("場所", it.where)))
            .when(Boolean(it.title), (el) => el.child(line("作業", it.title)))
            .when(it.yesno && Boolean(it.desc), (el) => el.child(line("説明", it.desc)))
            .when(it.yesno, (el) => el
              .child(div().max_h(160).overflow_y_scrollbar().p(8).bg(C.frame).border(1).border_color(C.edge).text_size(12).whitespace_normal().text_color(C.text).child(it.cmd))
              .when(Boolean(it.rule), (e) => e.child(line("決まり", it.rule))))
            .when(!it.yesno, (el) => el.child(div().text_color(C.alert).font_semibold().whitespace_normal().child(`判断が要る: ${it.ask}`)))
            .when(Boolean(it.note), (el) => el.child(div().text_size(11).text_color(C.alert).whitespace_normal().child(it.note)))
            .child(h_flex().gap(8).justify_end()
              .when(it.yesno, (el) => el
                .child(btn(`see-${it.address}`, "画面で見る", C.go, () => this.view(it), false))
                .child(btn(`no-${it.address}`, "断る", C.deny, () => this.answer(it.address, false), it.busy))
                .child(btn(`yes-${it.address}`, "許可", C.allow, () => this.answer(it.address, true), it.busy || !it.sendable)))
              .when(!it.yesno, (el) => el
                .child(btn(`go-${it.address}`, "そのペインへ移る", C.go, () => this.view(it), false))))))));
  }
}
