export function hasClass(node, name) {
  return (node.getAttribute("class") ?? "").split(/\s+/).includes(name);
}

export function tableOf(node) {
  let parent = node.parentNode;
  while (parent && parent.nodeName !== "TABLE") parent = parent.parentNode;
  return parent;
}

export function captionOf(table) {
  const caption = Array.from(table.children).find((child) => child.nodeName === "CAPTION");
  return caption ? caption.textContent.trim() : "";
}

export function locationText(details) {
  return Array.from(details.childNodes)
    .filter((node) => node.nodeName !== "SUMMARY" && node.nodeName !== "PRE")
    .map((node) => node.textContent ?? "")
    .join("")
    .replace(/\s+/g, " ")
    .trim();
}
