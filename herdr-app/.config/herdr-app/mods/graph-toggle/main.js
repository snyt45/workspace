// タブの右の「Git」ボタン。右パネルの git-graph を出す / 隠す。
// 同梱のタブ（sheet-tabs）を複製してボタンを足すと herdr の更新に付いていかなくなるので、ボタンだけを別の部品にしている。
import { View } from "gpui-kit";
import { h_flex } from "gpui-base";
import { layout, run, theme } from "herdr";

const find = (n, id) => (n?.id === id ? n : (n?.children ?? []).map((c) => find(c, id)).find(Boolean));

export default class GraphToggle extends View {
  render() {
    const t = theme();
    const panel = find(layout(), "panel");
    const on = panel && !panel.hidden && find(panel, "panel-body")?.active === "graph";
    return h_flex().size_full().items_end().child(h_flex().h(35).items_center()
      .child(h_flex().id("graph-button").h(28).px(9).flex_none().items_center().rounded(7).text_size(12.5).cursor_pointer()
        .when(on, (x) => x.bg(t.selected)).text_color(on ? t.foreground : t.muted).hover((x) => x.bg(t.hover))
        .on_click(() => {
          if (on) run("layout.hide", { id: "panel" });
          else { run("layout.select", { stack: "panel-body", child: "graph" }); run("layout.show", { id: "panel" }); }
        })
        .child("Git")));
  }
}
