// 左のサイドバーの Agents の欄。space ごとに1枚のカードを並べ、カードの中にリードと作業者の顔を置く。
// 状態は顔の輪の色と印で出し、こちら待ち（判断待ち・報告あり）と作業中だけ、名前と作業の一言を行で出す。
// 顔にはキャラの Lv と、進化の絵が付く（「Lv（経験値）」の節に決まりがまとまっている）。
// 終わった瞬間の「+経験値」、会心、連鎖、作業者を閉じた時にリードへ経験値を託す演出は「手応え」の節。
// 同梱の sheet-side（part: "agents"）の代わりに、layouts/main-mods.json の agents の枠から呼ばれる。
// 戻すときは main-mods.json の "agent-cards" を "sheet-side" に戻す。
// 1ファイルにしているのは、dotfiles からリンクで置くと、mod の中の相対 import が読み込みで拒まれるため。
import { View, div, image, svg } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { agents, appHome, checking, exec, home, readTextFile, writeTextFile, terminals, spaces, focused, run, setAgentOrder, layout, theme } from "herdr";

// ───────────────────────── 決まり ─────────────────────────

const ASSETS = "mods/agent-cards";

// 役。タブ名で見分ける（リードは lead タブ、作業者は workers <リポジトリ名> タブ）。
// この名前の正本は lead スキル（~/.claude/skills/lead/SKILL.md の「タブ名の約束」）で、ここは読む側。見分けるのは describe()。
// face は顔の大きさ、rank はカードの中の並び
const ROLES = {
  lead: { face: 24, rank: 0 },
  worker: { face: 24, rank: 2 },
};
const NO_ROLE = { face: 18, rank: 1 };  // 役の無いエージェントは、そのプログラムのアイコンのまま

// キャラクターの一覧は characters.json が正本（id・名前・役・絵のファイル名）。絵は <file>-<段階>-<コマ>.svg（24×24、段階は1〜3の進化、コマは1と2）。forms は段階ごとの呼び名。
// ペインの名前が一覧の名前と同じならその絵を出す。無い・一覧に無いときは、端末の番号から選んだ絵と、その絵の名前を出す
let CHARACTERS = [];
let charactersText = "";
async function loadCharacters() {
  const text = await readTextFile(`${appHome()}/mods/agent-cards/characters.json`).catch(() => null);
  if (!text || text === charactersText) return false;
  try {
    CHARACTERS = JSON.parse(text).characters ?? [];
    charactersText = text;
    return true;
  } catch { return false; }
}
const POSE_MS = 700;  // 作業中、2コマを入れ替える周期（片方のコマは約 POSE_MS/2 の間出る）

// 色の付く状態。並びは急ぎの順（判断待ち → 報告あり → 作業中）で、帯と YOU の色を決めるのに使う。
// 色はテーマの同じ名前の色（t.blocked / t.done / t.working）
const SHOWN_STATES = ["blocked", "done", "working"];
const WAITING_STATES = ["blocked", "done"];  // こちら待ち

// 輪の寸法。どれも整数にする（半端な px だと、重ねた輪の中心が 0.5px ずれて見える）
const RING_GAP = 5;   // 顔の縁から状態の輪の外側まで
const LV_ROW = 11;   // 顔の真下の、Lv の段の高さ
const FOCUS_GAP = 4;  // 状態の輪の外側から、見ている物の輪の外側まで。見ていない顔も同じ場所を空けて、並びを動かさない
const NARROW_BELOW = 160;  // サイドバーがこれより狭いと、顔だけの縦の列にする（sheet-side と同じ境）

// 見た目（テーマ themes/dungeon.json に合わせた小物）。カードの角は立てる（丸めない）
const HERE_EDGE = "#8a5f33";  // いま見ている space のカードの縁。承認のフロート（mods/approve）の枠と同じ金茶
const HEADING_ICON = `${ASSETS}/icon-skull.svg`;  // 見出し「Agents」の前の骸骨（7×7 ドットを 2px で描いた 14px）

// ───────────────────────── Lv（経験値） ─────────────────────────
// 経験値の元は、画面が見られる事実だけ（モデルは使わない）:
//   作業中 → 終わり（done / idle）で finish、作業していた時間（判断待ちを除く）の分ごとに perMinute（maxMinutes まで）。
//   判断待ちに quickMs 以内で答えると quick。sulkMs 以上放っておくとすねて、次に終わった時の経験値が半分。
// 名前（characters.json の name）ごとに貯めるので、名前を引き継げば Lv も引き継ぐ。貯めた値は STATE_FILE（dotfiles の外）。
// ファイルには xp（名前 → 経験値）、epoch（名前 → 0 に戻した回数）、given（託した作業者の端末の番号 → 中身）を置く。
// Lv n → n+1 に要る経験値は LV_STEP × n。EVOLVE_AT の Lv で絵が育つ（段階 2・3）。
const XP = { finish: 10, perMinute: 1, maxMinutes: 20, quick: 3, quickMs: 2 * 60e3, sulkMs: 10 * 60e3, minWorkMs: 10e3 };
const LV_STEP = 10;
const EVOLVE_AT = [10, 25];
const CELEBRATE_MS = 3500;  // 上がった時の演出の長さ
const GOLD = "#f2c94c";
const STATE_FILE = `${home()}/.local/state/herdr-app/agent-cards.json`;

const xpToReach = lv => LV_STEP * lv * (lv - 1) / 2;
const stageOf = lv => 1 + EVOLVE_AT.filter(n => lv >= n).length;
function levelOf(xp) { let lv = 1; while (xpToReach(lv + 1) <= xp) lv++; return lv; }

let xpTable = {};         // 名前 → 経験値
let epochs = {};          // 名前 → 0 に戻した回数。ファイルと合わせる時、回の多い方の経験値を取る
let given = {};           // 託した作業者の端末の番号 → { from, to, xp, at }。同じ作業者を二度託さない
let savedText = null;    // 最後に読み書きしたファイルの中身（書く時の「まだ同じか」の確認に使う）
let xpReady = false;
let xpDirty = false;
const watching = new Map();     // 端末の番号 → 状態の移り変わりの控え
const celebrating = new Map();  // 名前 → { until, evolved }

const progress = name => {
  const xp = xpTable[name] ?? 0, lv = levelOf(xp);
  return { xp, lv, stage: stageOf(lv), next: xpToReach(lv + 1) - xp };
};

function award(name, amount, now) {
  const before = progress(name);
  xpTable[name] = before.xp + amount;
  xpDirty = true;
  const after = progress(name);
  if (after.lv > before.lv) celebrating.set(name, { until: now + CELEBRATE_MS, evolved: after.stage > before.stage });
}

// 1体ぶんの状態の移り変わりを見て、経験値を渡す。最初に見た時は、エージェントの since から数え始める（mod を読み直しても続く）
function observe(p, now) {
  let w = watching.get(p.address);
  if (!w) {
    w = { status: p.status, workSince: p.since ?? now, worked: 0, blockedSince: p.since ?? now, sulk: false, last: p };
    watching.set(p.address, w);
    return;
  }
  w.last = p;  // 閉じた後に、名前・space・絵を使う
  w.goneAt = null;
  if (p.status === w.status) return;
  const was = w.status;
  w.status = p.status;
  if (was === "working") w.worked += now - w.workSince;
  if (p.status === "working") { w.workSince = now; if (was !== "blocked") w.worked = 0; }
  if (p.status === "blocked") w.blockedSince = now;
  if (was === "blocked") {
    const waited = now - w.blockedSince;
    if (waited >= XP.sulkMs) w.sulk = true;
    else if (waited <= XP.quickMs && p.status === "working") {
      award(p.character.name, XP.quick, now);
      pop(p.address, `+${XP.quick}`);
    }
  }
  if (was === "working" && (p.status === "done" || p.status === "idle") && w.worked >= XP.minWorkMs) {
    const base = XP.finish + XP.perMinute * Math.min(XP.maxMinutes, Math.floor(w.worked / 60e3));
    const crit = Math.random() < JUICE.crit;
    const chain = chainUp(now);
    const gain = (w.sulk ? Math.floor(base / 2) : base) * (crit ? JUICE.critTimes : 1)
      + Math.min(JUICE.comboMax, JUICE.comboStep * (chain - 1));
    award(p.character.name, gain, now);
    pop(p.address, `${crit ? "会心 " : ""}${chain >= 2 ? `${chain} COMBO ` : ""}+${gain}`, crit || chain >= 2);
    w.sulk = false;
    w.worked = 0;
  }
}

// ファイルとの読み書き。ほかの人が書いていたら、名前ごとに、0 に戻した回の多い方を、同じ回なら経験値の大きい方を取る
const mergeXp = text => {
  try {
    const file = JSON.parse(text);
    for (const [name, xp] of Object.entries(file.xp ?? {})) {
      const theirs = file.epoch?.[name] ?? 0, mine = epochs[name] ?? 0;
      if (theirs > mine) { epochs[name] = theirs; xpTable[name] = xp; }
      else if (theirs === mine) xpTable[name] = Math.max(xpTable[name] ?? 0, xp);
    }
    Object.assign(given, file.given ?? {});
  } catch {}
};
async function loadXp() {
  await exec("mkdir", ["-p", STATE_FILE.replace(/\/[^/]+$/, "")]).catch(() => {});
  savedText = await readTextFile(STATE_FILE).catch(() => null);
  if (savedText) mergeXp(savedText);
  xpReady = true;
}
async function saveXp() {
  const old = Date.now() - HANDOFF.keepMs;
  given = Object.fromEntries(Object.entries(given).filter(([, g]) => g.at > old));
  const text = JSON.stringify({ xp: xpTable, epoch: epochs, given }, null, 1);
  try {
    await writeTextFile(STATE_FILE, text, savedText);
    savedText = text;
    xpDirty = false;
  } catch {
    savedText = await readTextFile(STATE_FILE).catch(() => savedText);
    if (savedText) mergeXp(savedText);
  }
}

// 1秒ごと。変わった物があれば true（描き直す）
async function tick() {
  if (!xpReady) return false;
  const now = Date.now();
  const people = topLevelAgents().map(describe).filter(p => p.character);
  const alive = new Set(people.map(p => p.address));
  const terms = new Set(terminals().map(k => k.address));
  for (const [address, w] of watching) {
    if (alive.has(address)) continue;
    w.goneAt ??= now;
    // 一覧から消えても、端末が残っている・つながりが切れて何も見えない・消えて間もない時は、閉じたとみなさない
    if (terms.size === 0 || terms.has(address) || now - w.goneAt < HANDOFF.graceMs) continue;
    watching.delete(address);
    const lead = people.find(p => p.space === w.last.space && p.role === "lead");
    if (w.last.role === "worker" && lead) await handOff(w.last, lead, now);
  }
  let expired = false;
  for (const [name, c] of celebrating) if (c.until <= now) { celebrating.delete(name); expired = true; }
  for (const p of people) observe(p, now);
  const changed = xpDirty || expired || [...effects.values()].some(e => !e.timed);
  if (xpDirty) await saveXp();
  return changed;
}

// 顔の隅の小さな Lv。上がった時だけ、金色で「Lv UP」「進化!」に変わる
function lvBadge(t, p) {
  const up = celebrating.get(p.character.name);
  const { lv, stage } = p.prog;
  return div().absolute().bottom(0).left(0).right(0).h(LV_ROW).flex().justify_center().items_center()
    .child(div().px(3).rounded(3).text_size(8).font_bold().whitespace_nowrap()
      .bg(up ? GOLD : "#00000000").text_color(up ? "#1c1424" : stage >= 3 ? GOLD : t.dim)
      .child(up ? (up.evolved ? "進化" : "Lv UP") : `Lv.${lv}`));
}

// ホバーの文: 名前・Lv・いまの姿、経験値と次まで、すねている時はそのこと
function tip(p) {
  if (!p.prog) return [p.name, p.caption].filter(Boolean).join(" — ");
  const { lv, xp, next, stage } = p.prog;
  const sulking = p.status === "blocked" && p.since && Date.now() - p.since >= XP.sulkMs;
  return [
    `${p.name} Lv.${lv}（${p.character.forms?.[stage - 1] ?? ""}）`,
    `経験値 ${xp} ／ 次の Lv まで ${next}`,
    sulking ? "判断待ちを放っておかれて、すねている（次の経験値が半分）" : "",
    p.caption,
  ].filter(Boolean).join("\n");
}

// ───────────────────────── 手応え ─────────────────────────
// 気持ちよく返ってくる物を少しだけ。どれもサイドバーの中で動き、数秒で消える。
//   ・終わった瞬間、顔から「+経験値」の字が浮かんで消える（判断待ちにすぐ答えた時も）
//   ・会心: 終わった時に crit の確率で、経験値が critTimes 倍。字が「会心 +36」になる
//   ・連鎖: comboMs 以内に続けて終わると「3 COMBO +16」。2つ目から comboStep ずつ上乗せ（comboMax まで）
//   ・見出しの下のバー: 作業中・判断待ち・報告あり・待機の割合
//   ・託す: 作業者を閉じると、顔から光の玉が同じ space のリードへ飛び、その名前の経験値がリードへ移る。
//     名前の経験値は 0 に戻る（次にその名前で立てた作業者は Lv1 から）。リードのいない space なら名前に残す
// 動きは transition（GPUI の中で動く）。字や玉を出した描画の次に行き先を変えると、そこへ動く
const JUICE = { floatMs: 1200, crit: 1 / 12, critTimes: 3, comboMs: 5 * 60e3, comboStep: 2, comboMax: 10 };
const HANDOFF = { graceMs: 5000, flyMs: 800, fadeMs: 1000, showMs: 5000, keepMs: 7 * 24 * 3600e3 };

const effects = new Map();  // id → { kind: "float" | "handoff", ..., moved: 行き先へ動かしたか, timed: 時間を決めたか }
const slots = new Map();     // 作業者の端末の番号 → カードの中で何番目の顔か（閉じた後、同じ場所に影を残す）
const rowWidths = new Map(); // space → 顔の段の幅（玉の飛ぶ場所の計算に使う）
const combo = { count: 0, last: 0 };
let effectId = 0;

const pop = (address, text, loud = false) => effects.set(++effectId, { kind: "float", address, text, loud });  // loud: 会心と連鎖は大きく赤みに

function chainUp(now) {
  combo.count = now - combo.last <= JUICE.comboMs ? combo.count + 1 : 1;
  combo.last = now;
  return combo.count;
}

// 閉じた作業者の経験値を、同じ space のリードへ移す。ファイルを読み直してから、二度移していないかを見る
async function handOff(worker, lead, now) {
  const text = await readTextFile(STATE_FILE).catch(() => null);
  if (text) { mergeXp(text); savedText = text; }
  const from = worker.character.name, to = lead.character.name, xp = xpTable[from] ?? 0;
  if (given[worker.address] || xp <= 0 || from === to) return;
  given[worker.address] = { from, to, xp, at: now };
  xpTable[from] = 0;
  epochs[from] = (epochs[from] ?? 0) + 1;
  award(to, xp, now);
  effects.set(++effectId, { kind: "handoff", space: worker.space, person: worker, from, to, lead: lead.address, xp, slot: slots.get(worker.address) ?? 99 });
}

// 出したばかりの演出に、動かす時と消す時を決める。託す時は、玉が着いたらリードに「+経験値」
function launch(cx) {
  for (const [id, e] of effects) {
    if (e.timed) continue;
    e.timed = true;
    const later = (ms, change) => cx.timer.after(ms, cx => { change(); cx.notify(); launch(cx); });
    later(60, () => { e.moved = true; });
    if (e.kind === "float") { later(JUICE.floatMs + 150, () => effects.delete(id)); continue; }
    later(60 + HANDOFF.flyMs, () => { e.arrived = true; pop(e.lead, `+${e.xp}`); });
    later(60 + HANDOFF.flyMs + HANDOFF.fadeMs, () => { e.gone = true; });
    later(HANDOFF.showMs, () => effects.delete(id));
  }
}

// 顔から浮かぶ字
const floatText = (id, f) => div().id(`fx-${id}`).absolute().left(-24).right(-24).top(f.moved ? -14 : 6)
  .opacity(f.moved ? 0 : 1).flex().justify_center()
  .transition("top", { duration: JUICE.floatMs, easing: "ease-out" })
  .transition("opacity", { duration: JUICE.floatMs, easing: "ease-in" })
  .child(div().px(3).rounded(3).bg("#110b07cc").whitespace_nowrap().font_bold()
    .text_size(f.loud ? 11.5 : 10).text_color(f.loud ? "#ff9a5c" : GOLD).child(f.text));

const floatsOn = address => [...effects].filter(([, e]) => e.kind === "float" && e.address === address)
  .map(([id, f]) => floatText(id, f));

// 閉じた作業者の影。元の場所に残り、玉が飛んだあと消える
function ghostFace(t, h) {
  const size = ROLES.worker.face, ringBox = size + RING_GAP * 2, box = ringBox + FOCUS_GAP * 2;
  return div().id(`ghost-${h.person.address}`).relative().w(box).h(box + LV_ROW).flex_none()
    .opacity(h.moved ? 0 : 0.85).transition("opacity", { duration: HANDOFF.fadeMs, delay: HANDOFF.flyMs, easing: "ease-in" })
    .child(div().absolute().top(FOCUS_GAP).left(FOCUS_GAP).size(ringBox).rounded_full().border(1.5).border_color(GOLD)
      .flex().items_center().justify_center().child(roleIcon(t, { ...h.person, status: "idle" }, size)));
}

// 光の玉。顔の段の中で、影の顔の真ん中からリードの顔の真ん中へ飛ぶ。
// 段は flex_wrap なので、並びの幅と間（gap 2）から、それぞれの顔の場所を計算する
function orb(h, items, width) {
  const sizes = items.map(x => x === "|" ? [1, 16] : [boxOf(x), boxOf(x) + LV_ROW]);
  const at = i => {
    let x = 0, y = 0, lineH = 0;
    for (let k = 0; k < i; k++) {
      x += sizes[k][0] + 2; lineH = Math.max(lineH, sizes[k][1]);
      if (x + sizes[k + 1][0] > width) { x = 0; y += lineH + 2; lineH = 0; }
    }
    return { left: x + sizes[i][0] / 2 - 5, top: y + sizes[i][0] / 2 - 5 };
  };
  const lead = items.findIndex(x => x.address === h.lead);
  const p = at(h.moved && lead >= 0 ? lead : items.indexOf(h));
  return div().id(`orb-${h.person.address}`).absolute().left(p.left).top(p.top).size(10).rounded_full()
    .bg(GOLD).border(2).border_color("#fff3c4")
    .transition("left", { duration: HANDOFF.flyMs, easing: "ease-in-out" })
    .transition("top", { duration: HANDOFF.flyMs, easing: "ease-in-out" });
}

const boxOf = x => (ROLES[x.kind === "handoff" ? "worker" : x.role] ?? NO_ROLE).face + RING_GAP * 2 + FOCUS_GAP * 2;

// 見出しの下のバー: 状態ごとの割合（見本 C の、魔物の割合のバーの形）。flex_grow を数にして幅を分ける
const stateBar = (t, people) => h_flex().absolute().left(8).right(8).bottom(0).h(3).bg(alpha(t.foreground, "14"))
  .children(["working", "blocked", "done", "idle"].map(s => [s, people.filter(p => p.status === s).length])
    .filter(([, n]) => n > 0).map(([s, n]) => div().flex_grow(n).flex_basis(0).h_full().bg(t[s] ?? t.dim)));

// ───────────────────────── main ─────────────────────────

let generation = 0;

export default class AgentCards extends View {
  init(_props, cx) {
    cx.spawn(async cx => { if (await loadCharacters()) cx.notify(); });
    cx.timer.every(5000, cx => cx.spawn(async cx => { if (await loadCharacters()) cx.notify(); }));
    if (checking()) return;
    const mine = ++generation;  // 読み込み直しで古い timer が残っても、新しい方だけが動く
    cx.spawn(async cx => { await loadXp(); cx.notify(); });
    cx.timer.every(1000, cx => { if (mine === generation) cx.spawn(async cx => { if (await tick()) { cx.notify(); launch(cx); } }); });
  }

  render() {
    const t = theme();
    const people = topLevelAgents().map(describe);
    const viewing = viewedAgent(people);
    const groups = groupBySpace(people);
    const narrow = sidebarWidth() < NARROW_BELOW;
    rememberOrder(groups.flatMap(g => g.members));

    return v_flex().size_full().min_h(0).text_size(13)
      .when(!narrow, el => el.child(heading(t, people)))
      .child(v_flex().id("agent-cards").flex_1().min_h(0).px(narrow ? 0 : 8).pb(8).gap(6)
        .overflow_y_scrollbar().mode("hover")
        .children(narrow
          ? groups.flatMap(g => g.members).map(p => h_flex().justify_center().child(face(t, p, viewing)))
          : groups.map(g => spaceCard(t, g, viewing))));
  }
}

// 「Agents 7  YOU 2」。YOU はこちら待ちの数で、色は一番急ぐ状態の色
function heading(t, people) {
  const waiting = people.filter(p => WAITING_STATES.includes(p.status));
  return h_flex().relative().h(30).mx(8).mt(6).px(8).gap(6).flex_none().items_center()
    .text_size(11.5).font_medium().text_color(t.dim)
    .child(image(HEADING_ICON).size(14).flex_none())
    .child("Agents")
    .when(people.length > 0, el => el.child(div().opacity(0.8).child(String(people.length))).child(stateBar(t, people)))
    .when(waiting.length > 0, el => el.child(div().text_size(10.5).font_semibold()
      .text_color(t[mostUrgent(waiting)]).child(`YOU ${waiting.length}`)));
}

// ───────────────────────── カード ─────────────────────────

// space 1つ分。見出し、顔の段、行。枠（顔と行の外）を押すと、その space のリードへ（いなければ space へ）
function spaceCard(t, { space, members, urgent }, viewing) {
  const leads = members.filter(p => p.role === "lead");
  const others = members.filter(p => p.role !== "lead");
  const lines = members.filter(p => SHOWN_STATES.includes(p.status));
  const here = space.active || members.some(p => p.address === viewing);
  const lead = leads[0];
  others.forEach((p, i) => slots.set(p.address, i));
  // 閉じた作業者の影を、元の場所に差し込む（託す演出の間だけ）
  const handoffs = [...effects.values()].filter(e => e.kind === "handoff" && e.space === space.id);
  const row = [...others];
  for (const h of handoffs) if (!h.gone) row.splice(Math.min(h.slot, row.length), 0, h);
  const items = [...leads, ...(leads.length > 0 && row.length > 0 ? ["|"] : []), ...row];

  return div().id(`agent-space-${space.id}`).relative().flex_none().border_1()
    .bg(alpha(t.foreground, here ? "14" : "08")).border_color(here ? HERE_EDGE : alpha(t.foreground, "12"))
    .cursor_pointer().hover(s => s.bg(alpha(t.foreground, here ? "1a" : "10")).border_color(here ? HERE_EDGE : alpha(t.foreground, "2a")))
    .tooltip(lead ? `${space.name} の lead へ` : space.name)
    .on_click(() => lead ? run("pane.focus", { pane: lead.pane }) : run("space.select", { id: space.id }))
    // 左の帯は、こちら待ちの色だけに使う
    .when(WAITING_STATES.includes(urgent), el => el.child(div().absolute().left(0).top(8).bottom(8).w(4).rounded(2).bg(t[urgent])))
    .child(v_flex().px(10).pt(7).pb(8).gap(7)
      .child(div().min_w(0).truncate().text_size(12.5).font_semibold()
        .text_color(here ? t.foreground : t.muted).child(space.name))
      .child(h_flex().id(`faces-${space.id}`).relative().gap(2).mx(-FOCUS_GAP).items_center().flex_wrap()
        .on_size_change(size => rowWidths.set(space.id, size.width))
        .children(items.map(x => x === "|" ? div().w(1).h(16).bg(t.border).flex_none()
          : x.kind === "handoff" ? ghostFace(t, x) : face(t, x, viewing)))
        .children(handoffs.filter(h => !h.arrived && !h.gone).map(h => orb(h, items, rowWidths.get(space.id) ?? Infinity))))
      .children(handoffs.map(h => div().text_size(10.5).font_semibold().text_color(GOLD)
        .child(`${cap(h.from)} は ${cap(h.to)} に ${h.xp} の経験値を託した`)))
      .when(lines.length > 0, el => el.child(v_flex().gap(2).children(lines.map(p => line(t, p, viewing))))));
}

// ───────────────────────── 顔 ─────────────────────────

// 顔のまわりに重ねる物: 状態の輪、作業中の回る弧、右上の印（! / 点）、見ている物の外側の輪。
// どれも同じ大きさの箱に、整数の余白で重ねて、中心をそろえる
function face(t, p, viewing) {
  const size = (ROLES[p.role] ?? NO_ROLE).face;
  const ringBox = size + RING_GAP * 2;
  const color = stateColor(t, p.status);
  const layer = () => div().absolute().top(FOCUS_GAP).left(FOCUS_GAP).size(ringBox);

  const box = ringBox + FOCUS_GAP * 2;
  return goesToPane(t, p, div().id(`agent-${p.address}`).relative().w(box).h(box + LV_ROW).flex_none().rounded(10))
    .when(p.address === viewing, el => el.child(div().absolute().top(0).left(0).size(box).rounded_full()
      .bg(alpha(t.foreground, "1a")).border(2).border_color(t.foreground)))
    .child(layer().rounded_full().border(color ? 2.5 : 1.5).border_color(color ?? t.border)
      .when(Boolean(color), el => el.bg(alpha(color, "1f"))))
    .child(layer().flex().items_center().justify_center()
      .when(!color, el => el.opacity(0.5)).child(roleIcon(t, p, size)))
    .when(Boolean(p.prog) && celebrating.has(p.character.name), el => el.child(layer().rounded_full().border(3).border_color(GOLD)
      .loop("opacity", { from: 1, to: -1, period: 700, easing: "linear" })))
    .when(p.status === "working", el => el.child(layer().child(svg(`${ASSETS}/ring-arc.svg`).size(ringBox)
      .text_color(t.foreground).spin(1100))))
    .when(p.status === "blocked", el => el.child(cornerMark(t, 14).bg(t.blocked)
      .text_color(t.background).text_size(9).font_bold().child("!")))
    .when(p.status === "done", el => el.child(cornerMark(t, 10).bg(t.done)))
    // Lv は輪の外（顔の真下の段）に置く。回る弧・状態の輪・右上の印のどれとも重ならない
    .when(Boolean(p.prog), el => el.child(lvBadge(t, p)))
    .children(floatsOn(p.address));
}

// 輪の右上に乗る丸。カードの地の色で縁取って、輪から浮かせる
const cornerMark = (t, size) => div().absolute().top(FOCUS_GAP - 2).right(FOCUS_GAP - 2).size(size).rounded_full()
  .border(2).border_color(t.chrome).flex().items_center().justify_center();

// 役の絵。1コマ目と2コマ目を重ね、作業中だけ、2枚の透明度を native の loop で逆向きに振って入れ替える。
// 2コマ目は形が動く（弾む・翼が上下する）ので、2コマ目を出す間は1コマ目を消す（重ねたままだと1コマ目のはみ出しが透ける）。
// 値の幅を 0..1 の外（-15..16）まで取ると、0 と 1 に張り付く時間が長く、切り替わりは一瞬になる（ドット絵がにじまない）。
// 作業中でなければ1コマ目で止まる。タイマーは使わない
function roleIcon(t, p, size) {
  if (!p.character) return programIcon(t, p.program, size * 0.8);
  const frame = n => image(`${ASSETS}/${p.character.file}-${p.prog.stage}-${n}.svg`).absolute().inset_0().size(size);
  const swing = (from, to) => ({ from, to, period: POSE_MS, easing: "linear" });
  if (p.status !== "working") return div().relative().size(size).flex_none().child(frame(1));
  return div().relative().size(size).flex_none()
    .child(frame(1).loop("opacity", swing(16, -15)))
    .child(frame(2).loop("opacity", swing(-15, 16)));
}

// ペインの名前の絵。無ければ、役の中から端末の番号（t19n など）の文字で決める。同じエージェントはいつも同じ姿
function characterOf(p) {
  const named = CHARACTERS.find(c => c.name === p.pane_name);
  if (named) return named;
  const pool = CHARACTERS.filter(c => c.role === p.role);
  if (!pool.length) return null;
  let h = 0;
  for (const c of p.address) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  return pool[h % pool.length];
}

function programIcon(t, program, size) {
  if (!program?.icon) return div().size(size);
  return program.tint
    ? svg(program.icon).size(size).flex_none().text_color(t.foreground)
    : image(program.icon).size(size).flex_none();
}

// ───────────────────────── 行 ─────────────────────────

// 1体1行。1行目に印と名前、2行目に作業の一言。高さをそろえるため、一言は1行で切る（全文はホバー）
function line(t, p, viewing) {
  const color = stateColor(t, p.status);
  const sign = p.status === "working"
    ? svg(`${ASSETS}/spinner.svg`).size(10).text_color(color).spin(900)
    : p.status === "blocked"
      ? div().text_size(11).font_bold().text_color(color).child("!")
      : div().size(6).rounded_full().bg(color);

  return goesToPane(t, p, v_flex().id(`agent-line-${p.address}`).px(6).py(3).mx(-6).rounded(6).min_w(0))
    .when(p.address === viewing, el => el.bg(alpha(t.foreground, "14")))
    .child(h_flex().h(16).gap(6).items_center().min_w(0)
      .child(h_flex().w(10).flex_none().justify_center().child(sign))
      .child(div().min_w(0).truncate().text_size(11.5).font_semibold()
        .text_color(p.status === "blocked" ? color : t.foreground).child(p.name))
      .when(Boolean(p.prog), el => el.child(div().flex_none().text_size(10).text_color(t.dim).child(`Lv.${p.prog.lv}`))))
    .child(div().pl(16).min_w(0).truncate().text_size(11).text_color(t.dim).child(p.caption || " "));
}

// 顔と行に共通: 押すとそのエージェントのペインへ移る。カードの「リードへ」には伝えない
const goesToPane = (t, p, el) => el.cursor_pointer().hover(s => s.bg(t.hover))
  .tooltip(tip(p))
  .on_click((_e, cx) => { cx.stop_propagation(); run("pane.focus", { pane: p.pane }); });

// ───────────────────────── 部品 ─────────────────────────

// ほかのエージェントが起こした手伝い（親を持つエージェント）は出さない
function topLevelAgents() {
  const list = agents();
  const listed = new Set(list.map(a => a.address));
  const parentOf = new Map(terminals().map(k => [k.address, k.parent]));
  return list.filter(a => !listed.has(parentOf.get(a.address)));
}

// 1回の描画で何度も使う物を、エージェントごとに1度だけ求める。name は shortNames が後で埋める
function describe(a) {
  const role = a.tab_name === "lead" ? "lead" : /^workers\b/.test(a.tab_name ?? "") ? "worker" : null;
  const character = role ? characterOf({ ...a, role }) : null;
  return { ...a, role, character, prog: character ? progress(character.name) : null, caption: caption(a), name: cap(character?.name ?? a.pane_name) };
}

// 名前は小文字で持ち（hc の名前と同じ形）、見せるときだけ頭を大文字にする
const cap = s => s ? s[0].toUpperCase() + s.slice(1) : s;

// 作業の一言 = ターミナルの題。頭の飾り（✳ など）を外す。式は sheet-side/agents.js の clean と同じにしてある
function caption(a) {
  const title = (a.title ?? "")
    .replace(/^(?:\[ [!.] \] |[✋⏳]️?(?=\s)|(?!(?:\p{Emoji}️|[#*]⃣))[^\p{L}\p{N}\p{Ps}\p{Pi}\p{Emoji_Presentation}])+/u, "")
    .trim();
  return !title || /^[~/]/.test(title) || title === a.program?.name ? "" : title;
}

// いま見ているエージェント: herdr がフォーカスとして持つ物。無ければ、表示中のタブの物
function viewedAgent(people) {
  const now = focused();
  if (now?.agent) return now.agent;
  return people.find(p => p.tab === now?.tab)?.address ?? null;
}

// space ごとにまとめる。並びは状態で動かさない: カードは Spaces の一覧の順、中はリード → 役の無いエージェント → 作業者、
// 同じ役どうしはペインの順（agents() はタブ・ペインの順で返る。sort は安定なので、その順が残る）。
// こちら待ちは位置ではなく、帯・輪・印・YOU で知らせる
function groupBySpace(people) {
  const bySpace = new Map();
  for (const p of people) bySpace.set(p.space, [...(bySpace.get(p.space) ?? []), p]);
  return spaces()
    .filter(space => bySpace.has(space.id))
    .map(space => {
      const members = bySpace.get(space.id).sort((a, b) => rankOf(a) - rankOf(b));
      shortNames(members);
      return { space, members, urgent: mostUrgent(members) };
    });
}

const rankOf = p => (ROLES[p.role] ?? NO_ROLE).rank;

// 名前も絵も無いエージェントの呼び名（一覧を読む前など）。リードは L、作業者はタブの中の順に w1, w2…、役の無い物はタブ名
function shortNames(members) {
  const workerCount = new Map();
  for (const p of members) {
    if (p.name) continue;
    if (p.role === "lead") p.name = "L";
    else if (p.role === "worker") {
      const n = (workerCount.get(p.tab) ?? 0) + 1;
      workerCount.set(p.tab, n);
      p.name = `w${n}`;
    } else p.name = p.tab_name;
  }
}

// 一番急ぐ状態（blocked → done → working）。どれも無ければ null
const mostUrgent = people => SHOWN_STATES.find(s => people.some(p => p.status === s)) ?? null;
const stateColor = (t, status) => SHOWN_STATES.includes(status) ? t[status] : null;

// テーマの色に透明度を足す。#rrggbb 以外の色はそのまま返す
const alpha = (color, hex) => /^#[0-9a-f]{6}$/i.test(color) ? color + hex : color;

// 並びが変わったときだけ、herdr に伝える（次・前のエージェントへ移るキーの順になる）
let lastOrder = "";
function rememberOrder(people) {
  const order = people.map(p => p.address);
  if (order.join(" ") === lastOrder) return;
  lastOrder = order.join(" ");
  setAgentOrder(order);
}

function sidebarWidth() {
  const find = node => {
    if (node?.id === "sidebar") return node;
    for (const child of node?.children ?? []) {
      const found = find(child);
      if (found) return found;
    }
    return null;
  };
  return find(layout())?.size?.px ?? Infinity;
}
