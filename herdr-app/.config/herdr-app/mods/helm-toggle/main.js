// mod.open:helm-toggle で開くと、右パネルの helm を出す / 隠すをして、すぐ閉じる。
// helm の「Helm」ボタンと同じ動き（keys.json の1キーでは layout.select と layout.show を続けて呼べないため）。
import { View, div } from "gpui-kit";
import { closeOverlay, layout, props, run } from "herdr";

const find = (n, id) => (n?.id === id ? n : (n?.children ?? []).map((c) => find(c, id)).find(Boolean));

export default class HelmToggle extends View {
  init(_props, cx) {
    const { overlay } = props() ?? {};
    cx.spawn(async () => {
      const panel = find(layout(), "panel");
      const on = panel && !panel.hidden && find(panel, "panel-body")?.active === "helm";
      if (on) run("layout.hide", { id: "panel" });
      else {
        run("layout.select", { stack: "panel-body", child: "helm" });
        run("layout.show", { id: "panel" });
      }
      if (overlay) closeOverlay(overlay);
    });
  }

  render() {
    return div();
  }
}
