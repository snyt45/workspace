// 今のタブで lazygit を右に開く / 閉じる。
// - mod.open:lazygit-toggle（cmd-g）: 開閉して、すぐ閉じる overlay
// - props {role: "button"}: 右上の「Lazygit」ボタン（開いている間は色が付く）
import { View, div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { closeOverlay, focused, panes, props, run, terminals, theme } from "herdr";

// 今のタブで lazygit が動いているペイン
function lazygitPane() {
  const tab = focused()?.tab;
  if (!tab) return null;
  const lazygit = new Set(terminals().filter((t) => t.argv?.[0] === "lazygit").map((t) => t.address));
  return panes().find((p) => p.tab === tab && p.terminal && lazygit.has(p.terminal)) ?? null;
}

function toggle() {
  const p = lazygitPane();
  if (p) run("pane.close", { pane: p.pane });
  else run("pane.split", { direction: "right", argv: ["lazygit"] });
}

export default class LazygitToggle extends View {
  init(_props, cx) {
    const { overlay } = props() ?? {};
    if (!overlay) return;
    cx.spawn(async () => {
      toggle();
      closeOverlay(overlay);
    });
  }

  render() {
    if (props()?.role !== "button") return div();
    const t = theme();
    const on = Boolean(lazygitPane());
    return h_flex().size_full().pr(10).items_center().bg(t.chrome).border_b(1).border_color(t.border)
      .child(h_flex().id("lazygit-button").h(26).px(8).flex_none().items_center().rounded(6).text_size(12).cursor_pointer()
        .bg(on ? t.selected : t.chrome).text_color(on ? t.foreground : t.muted).hover((x) => x.bg(t.hover))
        .on_click(() => toggle())
        .child("Lazygit"));
  }
}
