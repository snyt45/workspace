// 左のサイドバーの Agents の欄。space ごとに1枚のカードを並べ、カードの中にリードと作業者の顔を置く。
// 状態は顔の輪の色と印で出し、こちら待ち（判断待ち・報告あり）と作業中だけ、名前と作業の一言を行で出す。
// 同梱の sheet-side（part: "agents"）の代わりに、layouts/main-mods.json の agents の枠から呼ばれる。
// 戻すときは main-mods.json の "agent-cards" を "sheet-side" に戻す。
// 1ファイルにしているのは、dotfiles からリンクで置くと、mod の中の相対 import が読み込みで拒まれるため。
import { View, div, image, svg } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { agents, appHome, readTextFile, terminals, spaces, focused, run, setAgentOrder, layout, theme } from "herdr";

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

// キャラクターの一覧は characters.json が正本（id・名前・役・絵のファイル名）。絵は <file>-1.svg と <file>-2.svg（16×16、コマは1と2）。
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
const FOCUS_GAP = 4;  // 状態の輪の外側から、見ている物の輪の外側まで。見ていない顔も同じ場所を空けて、並びを動かさない
const NARROW_BELOW = 160;  // サイドバーがこれより狭いと、顔だけの縦の列にする（sheet-side と同じ境）

// ───────────────────────── main ─────────────────────────

export default class AgentCards extends View {
  init(_props, cx) {
    cx.spawn(async cx => { if (await loadCharacters()) cx.notify(); });
    cx.timer.every(5000, cx => cx.spawn(async cx => { if (await loadCharacters()) cx.notify(); }));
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
  return h_flex().h(30).mx(8).mt(6).px(8).gap(6).flex_none().items_center()
    .text_size(11.5).font_medium().text_color(t.dim)
    .child("Agents")
    .when(people.length > 0, el => el.child(div().opacity(0.8).child(String(people.length))))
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

  return div().id(`agent-space-${space.id}`).relative().flex_none().rounded(8).border_1()
    .bg(alpha(t.foreground, here ? "14" : "08")).border_color(alpha(t.foreground, here ? "48" : "12"))
    .cursor_pointer().hover(s => s.bg(alpha(t.foreground, here ? "1a" : "10")).border_color(alpha(t.foreground, here ? "48" : "2a")))
    .tooltip(lead ? `${space.name} の lead へ` : space.name)
    .on_click(() => lead ? run("pane.focus", { pane: lead.pane }) : run("space.select", { id: space.id }))
    // 左の帯は、こちら待ちの色だけに使う
    .when(WAITING_STATES.includes(urgent), el => el.child(div().absolute().left(0).top(8).bottom(8).w(4).rounded(2).bg(t[urgent])))
    .child(v_flex().px(10).pt(7).pb(8).gap(7)
      .child(div().min_w(0).truncate().text_size(12.5).font_semibold()
        .text_color(here ? t.foreground : t.muted).child(space.name))
      .child(h_flex().gap(2).mx(-FOCUS_GAP).items_center().flex_wrap()
        .children(leads.map(p => face(t, p, viewing)))
        .when(leads.length > 0 && others.length > 0, el => el.child(div().w(1).h(16).bg(t.border).flex_none()))
        .children(others.map(p => face(t, p, viewing))))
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

  return goesToPane(t, p, div().id(`agent-${p.address}`).relative().size(ringBox + FOCUS_GAP * 2).flex_none().rounded_full())
    .when(p.address === viewing, el => el.bg(alpha(t.foreground, "1a"))
      .child(div().absolute().inset_0().rounded_full().border(2).border_color(t.foreground)))
    .child(layer().rounded_full().border(color ? 2.5 : 1.5).border_color(color ?? t.border)
      .when(Boolean(color), el => el.bg(alpha(color, "1f"))))
    .child(layer().flex().items_center().justify_center()
      .when(!color, el => el.opacity(0.5)).child(roleIcon(t, p, size)))
    .when(p.status === "working", el => el.child(layer().child(svg(`${ASSETS}/ring-arc.svg`).size(ringBox)
      .text_color(t.foreground).spin(1100))))
    .when(p.status === "blocked", el => el.child(cornerMark(t, 14).bg(t.blocked)
      .text_color(t.background).text_size(9).font_bold().child("!")))
    .when(p.status === "done", el => el.child(cornerMark(t, 10).bg(t.done)));
}

// 輪の右上に乗る丸。カードの地の色で縁取って、輪から浮かせる
const cornerMark = (t, size) => div().absolute().top(FOCUS_GAP - 2).right(FOCUS_GAP - 2).size(size).rounded_full()
  .border(2).border_color(t.chrome).flex().items_center().justify_center();

// 役の絵。1コマ目の上に2コマ目を重ね、作業中だけ、2コマ目の透明度を native の loop で振る。
// 値の幅を 0..1 の外（-15..16）まで取ると、0 と 1 に張り付く時間が長く、切り替わりは一瞬になる（ドット絵がにじまない）。
// 作業中でなければ1コマ目で止まる。タイマーは使わない
function roleIcon(t, p, size) {
  if (!p.character) return programIcon(t, p.program, size * 0.8);
  const frame = n => image(`${ASSETS}/${p.character.file}-${n}.svg`).absolute().inset_0().size(size);
  return div().relative().size(size).flex_none()
    .child(frame(1))
    .when(p.status === "working", el => el.child(frame(2).loop("opacity", { from: -15, to: 16, period: POSE_MS, easing: "linear" })));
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
        .text_color(p.status === "blocked" ? color : t.foreground).child(p.name)))
    .child(div().pl(16).min_w(0).truncate().text_size(11).text_color(t.dim).child(p.caption || " "));
}

// 顔と行に共通: 押すとそのエージェントのペインへ移る。カードの「リードへ」には伝えない
const goesToPane = (t, p, el) => el.cursor_pointer().hover(s => s.bg(t.hover))
  .tooltip([p.name, p.caption].filter(Boolean).join(" — "))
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
  return { ...a, role, character, caption: caption(a), name: cap(character?.name ?? a.pane_name) };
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
