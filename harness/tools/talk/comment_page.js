(() => {
  const OWN = ".tk-card,.tk-bar,.tk-foot,script,style";
  const BLOCK = "table,ol,ul,p,pre,h1,h2,h3,blockquote,dl";
  const HIGHLIGHT = "talkComment";
  const STYLE = `
.tk-card{margin:8px 0 12px;border:1px solid var(--bd);border-left:3px solid var(--acc);border-radius:8px;background:var(--surface);padding:6px 12px 8px;font-size:14px}
.tk-card[hidden]{display:none}
.tk-card header{display:flex;gap:12px;align-items:baseline;color:var(--dim);font-size:12px}
.tk-card header b{color:var(--acc)}
.tk-card .tk-text{white-space:pre-wrap}
.tk-card .tk-quote{color:var(--muted);margin-top:4px;white-space:pre-wrap}
.tk-card .tk-field{min-height:52px;margin-top:4px;padding:5px 8px;background:var(--bg);border:1px solid var(--acc);border-radius:6px;white-space:pre-wrap;outline:none;caret-animation:manual}
.tk-card .tk-error{color:#f28b7d;font-size:12px;margin-top:4px}
.tk-button{cursor:pointer;color:var(--fg);border:1px solid var(--bd);border-radius:6px;padding:1px 9px;font-size:12px;background:var(--bg)}
.tk-button:hover{border-color:var(--acc)}
.tk-actions{display:flex;gap:6px;margin-top:4px}
.tk-bar{position:absolute;display:flex;gap:6px;background:var(--surface);border:1px solid var(--acc);border-radius:8px;padding:4px 6px;z-index:9}
.tk-foot{position:sticky;bottom:0;margin-top:24px;padding:8px 12px;background:var(--surface);border:1px solid var(--bd);border-radius:8px;font-size:13px}
.tk-foot[hidden]{display:none}
.tk-foot-row,.tk-foot-item{display:flex;gap:10px;align-items:baseline}
.tk-foot-row span,.tk-foot-item span{flex:1}
.tk-note{color:var(--dim);font-size:12px}
::highlight(${HIGHLIGHT}){background:#e3b34150}
`;

  let marks = null;
  let ready = false;
  let style = null;
  let footer = null;
  let bar = null;
  let cards = [];
  let listOpen = false;
  let observer = null;
  let revision = 0;
  const pendingOps = new Map();

  addEventListener(
    "keydown",
    (event) => {
      if (event.key === "Escape" && event.target?.closest?.(".tk-field")) {
        event.preventDefault();
        event.stopImmediatePropagation();
      }
    },
    true,
  );

  const el = (tag, className, text) => {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text) node.textContent = text;
    return node;
  };

  const button = (label, press) => {
    const node = el("button", "tk-button", label);
    node.type = "button";
    node.addEventListener("mousedown", (event) => event.preventDefault());
    node.addEventListener("click", (event) => {
      event.preventDefault();
      press(event);
    });
    return node;
  };

  const send = (message) => {
    try {
      window.talkSend(JSON.stringify(message));
      return true;
    } catch {
      return false;
    }
  };

  function textNodes() {
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
      acceptNode(node) {
        return node.parentElement?.closest(OWN) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
      },
    });
    const nodes = [];
    let at = 0;
    while (walker.nextNode()) {
      nodes.push({ node: walker.currentNode, start: at });
      at += walker.currentNode.length;
    }
    return nodes;
  }

  const joinedText = (nodes) => nodes.map((entry) => entry.node.data).join("");

  function offsetOf(node, offset, nodes) {
    const found = nodes.find((entry) => entry.node === node);
    return found ? found.start + offset : null;
  }

  function rangesFromOffsets(start, end, nodes) {
    const ranges = [];
    for (const entry of nodes) {
      const nodeStart = entry.start;
      const nodeEnd = entry.start + entry.node.length;
      const from = Math.max(start, nodeStart);
      const to = Math.min(end, nodeEnd);
      if (to <= from) continue;
      const range = document.createRange();
      range.setStart(entry.node, from - nodeStart);
      range.setEnd(entry.node, to - nodeStart);
      ranges.push(range);
    }
    return ranges;
  }

  function picked() {
    const selection = getSelection();
    if (!selection || !selection.rangeCount) return null;
    const range = selection.getRangeAt(0);
    if (range.collapsed) return null;
    if (range.startContainer.nodeType !== Node.TEXT_NODE || range.endContainer.nodeType !== Node.TEXT_NODE) return null;
    if (range.startContainer.parentElement?.closest(OWN) || range.endContainer.parentElement?.closest(OWN)) return null;
    const nodes = textNodes();
    const rawStart = offsetOf(range.startContainer, range.startOffset, nodes);
    const rawEnd = offsetOf(range.endContainer, range.endOffset, nodes);
    if (rawStart === null || rawEnd === null || rawEnd <= rawStart) return null;
    const raw = joinedText(nodes).slice(rawStart, rawEnd);
    const quote = raw.trim();
    if (!quote) return null;
    const start = rawStart + (raw.length - raw.trimStart().length);
    const end = rawEnd - (raw.length - raw.trimEnd().length);
    if (end <= start) return null;
    const ranges = rangesFromOffsets(start, end, nodes);
    if (ranges.length === 0) return null;
    return { start, end, quote, ranges, endNode: range.endContainer };
  }

  function anchorOfNode(node) {
    const element = node.nodeType === Node.TEXT_NODE ? node.parentElement : node;
    const section = element?.closest(".talk-choice") ?? null;
    const block = element?.closest(BLOCK) ?? (element === section ? section : null) ?? element;
    return { block, section };
  }

  function placeCard(card, block, section) {
    if (section && block === section) {
      section.append(card);
      return;
    }
    if (block && block !== document.body && block.isConnected && !block.closest(OWN)) {
      let below = block;
      while (below.nextElementSibling?.classList.contains("tk-card")) below = below.nextElementSibling;
      below.after(card);
      return;
    }
    document.body.insertBefore(card, footer && footer.parentNode === document.body ? footer : null);
  }

  function inHiddenTable(card) {
    const section = card.el.closest(".talk-choice");
    return Boolean(section?.hidden);
  }

  function newId() {
    const taken = new Set(cards.map((card) => card.id));
    let id;
    do {
      id = `k${Math.random().toString(36).slice(2, 9)}`;
    } while (taken.has(id));
    return id;
  }

  function showSaveError(card, failed) {
    card.saveFailed = failed;
    if (failed && !card.errorEl) {
      card.errorEl = el("div", "tk-error", "保存できませんでした");
      card.el.append(card.errorEl);
    } else if (!failed && card.errorEl) {
      card.errorEl.remove();
      card.errorEl = null;
    }
  }

  function renderCard(card) {
    card.el.replaceChildren();
    card.errorEl = null;
    const header = el("header");
    header.append(el("b", "", "コメント"));
    card.el.append(header);
    if (card.missing) card.el.append(el("div", "tk-quote", card.quote));
    if (card.writing) {
      const field = el("div", "tk-field");
      field.contentEditable = "plaintext-only";
      field.textContent = card.text;
      field.addEventListener("input", () => {
        card.text = field.innerText;
        renderFooter();
        save({ card, kind: "write" });
      });
      card.el.append(field);
      card.field = field;
      const actions = el("div", "tk-actions");
      actions.append(button("決める", () => decide(card)));
      card.el.append(actions);
    } else {
      card.field = null;
      card.el.append(el("div", "tk-text", card.text));
      const actions = el("div", "tk-actions");
      actions.append(button("直す", () => edit(card)), button("消す", () => removeCard(card, { notify: true })));
      card.el.append(actions);
    }
    if (card.saveFailed) showSaveError(card, true);
  }

  function focusField(card) {
    const field = card.field;
    if (!field) return;
    field.focus();
    const selection = getSelection();
    if (!selection) return;
    const range = document.createRange();
    range.selectNodeContents(field);
    range.collapse(false);
    selection.removeAllRanges();
    selection.addRange(range);
  }

  function attachCard(card) {
    if (marks) for (const range of card.ranges) marks.add(range);
    if (card.ranges.length > 0) {
      const { block, section } = anchorOfNode(card.ranges.at(-1).endContainer);
      placeCard(card.el, block, section);
    } else {
      document.body.insertBefore(card.el, footer && footer.parentNode === document.body ? footer : null);
    }
    card.el.hidden = inHiddenTable(card);
  }

  function addCard({ id, quote, start, end, text = "", ranges = [], missing = false, writing = false }) {
    const card = {
      id: id || newId(),
      quote,
      start,
      end,
      text,
      ranges,
      missing,
      writing,
      saveFailed: false,
      errorEl: null,
      field: null,
      el: el("div", "tk-card"),
    };
    card.el.dataset.id = card.id;
    cards.push(card);
    attachCard(card);
    renderCard(card);
    return card;
  }

  function save(operation = null) {
    revision += 1;
    if (operation) pendingOps.set(revision, operation);
    const comments = cards.map(({ id, quote, start, end, text }) => ({ id, quote, start, end, text }));
    send({ type: "save", revision, comments });
  }

  function comments() {
    return cards.filter((card) => card.text.trim());
  }

  function restoreRemoved(card) {
    cards.push(card);
    card.writing = true;
    card.saveFailed = true;
    attachCard(card);
    renderCard(card);
    renderFooter();
  }

  function removeCard(card, { notify = true } = {}) {
    for (const range of card.ranges) marks?.delete(range);
    card.el.remove();
    cards = cards.filter((other) => other !== card);
    renderFooter();
    if (notify) save({ card, kind: "delete" });
  }

  function edit(card) {
    card.writing = true;
    renderCard(card);
    focusField(card);
  }

  function decide(card) {
    if (card.field) card.text = card.field.innerText;
    if (!card.text.trim()) {
      removeCard(card, { notify: true });
      return;
    }
    card.writing = false;
    card.el.hidden = inHiddenTable(card);
    renderCard(card);
    renderFooter();
    save({ card, kind: "decide" });
  }

  function renderFooter() {
    if (!footer) return;
    const shown = comments();
    footer.replaceChildren();
    if (shown.length === 0) {
      footer.hidden = true;
      listOpen = false;
      return;
    }
    footer.hidden = false;
    const row = el("div", "tk-foot-row");
    row.append(
      el("span", "", `溜めたコメント ${shown.length}件`),
      button(listOpen ? "一覧を閉じる" : "一覧", () => {
        listOpen = !listOpen;
        renderFooter();
      }),
    );
    footer.append(row);
    if (!listOpen) return;
    for (const card of shown) {
      const item = el("div", "tk-foot-item");
      const head = card.quote.replace(/\s+/g, " ").slice(0, 18);
      item.append(el("span", "", `「${head}」 ${card.text}`));
      if (inHiddenTable(card)) {
        item.append(el("span", "tk-note", "別の質問の表にあります"));
      } else {
        item.append(button("そこへ移る", () => card.el.scrollIntoView({ block: "center" })));
      }
      item.append(button("消す", () => removeCard(card, { notify: true })));
      footer.append(item);
    }
  }

  function syncTables() {
    for (const card of cards) card.el.hidden = inHiddenTable(card);
    if (listOpen) renderFooter();
  }

  function hideBar() {
    bar?.remove();
    bar = null;
  }

  function showBar(spot) {
    const rect = spot.ranges[0].getBoundingClientRect();
    const bodyRect = document.body.getBoundingClientRect();
    bar = el("div", "tk-bar");
    bar.append(button("コメント", () => openComment(spot)));
    bar.style.left = `${rect.left - bodyRect.left}px`;
    bar.style.top = `${rect.bottom - bodyRect.top + 4}px`;
    document.body.append(bar);
  }

  function openComment(spot) {
    hideBar();
    getSelection()?.removeAllRanges();
    const card = addCard({
      quote: spot.quote,
      start: spot.start,
      end: spot.end,
      text: "",
      ranges: spot.ranges,
      writing: true,
    });
    focusField(card);
  }

  function onMouseUp(event) {
    if (event.target?.closest?.(OWN)) return;
    hideBar();
    const spot = picked();
    if (spot) showBar(spot);
  }

  function restoreComment(comment) {
    if (!comment || typeof comment.id !== "string") return;
    if (cards.some((card) => card.id === comment.id)) return;
    const nodes = textNodes();
    const joined = joinedText(nodes);
    let begin = comment.start;
    let end = comment.end;
    if (joined.slice(begin, end) !== comment.quote) {
      const at = joined.indexOf(comment.quote);
      if (at >= 0) {
        begin = at;
        end = at + comment.quote.length;
      } else {
        begin = -1;
      }
    }
    const ranges = begin >= 0 ? rangesFromOffsets(begin, end, nodes) : [];
    const missing = ranges.length === 0;
    const text = typeof comment.text === "string" ? comment.text : "";
    addCard({
      id: comment.id,
      quote: comment.quote,
      start: missing ? comment.start : begin,
      end: missing ? comment.end : end,
      text,
      ranges,
      missing,
      writing: !text.trim(),
    });
  }

  function setupUi() {
    if (style) return;
    marks = new Highlight();
    CSS.highlights.set(HIGHLIGHT, marks);
    style = el("style");
    style.textContent = STYLE;
    document.head.append(style);
    footer = el("div", "tk-foot");
    footer.hidden = true;
    document.body.append(footer);
    addEventListener("mouseup", onMouseUp, true);
    addEventListener("hashchange", syncTables);
    observer = new MutationObserver((records) => {
      if (records.some((record) => record.target.matches?.(".talk-choice"))) syncTables();
    });
    observer.observe(document.body, { attributes: true, attributeFilter: ["hidden"], subtree: true });
  }

  function takeOperation(message) {
    const operation = pendingOps.get(message.revision);
    pendingOps.delete(message.revision);
    return operation ?? null;
  }

  function receive(message) {
    if (!message || typeof message !== "object") return;
    if (message.type === "comments") {
      if (!ready) {
        ready = true;
        setupUi();
      }
      for (const comment of message.comments ?? []) restoreComment(comment);
      renderFooter();
    } else if (message.type === "saved") {
      const operation = takeOperation(message);
      if (operation && cards.includes(operation.card)) showSaveError(operation.card, false);
    } else if (message.type === "save_failed") {
      const operation = takeOperation(message);
      if (!operation) return;
      const card = operation.card;
      if (operation.kind === "delete") {
        restoreRemoved(card);
      } else if (operation.kind === "decide") {
        if (cards.includes(card)) {
          card.writing = true;
          card.saveFailed = true;
          renderCard(card);
          renderFooter();
        }
      } else if (cards.includes(card)) {
        showSaveError(card, true);
      }
    } else if (message.type === "remove") {
      let keptCard = null;
      for (const sent of message.comments ?? []) {
        const card = cards.find((it) => it.id === sent.id && it.text === sent.text);
        if (card) {
          removeCard(card, { notify: false });
        } else {
          const other = cards.find((it) => it.id === sent.id);
          if (other) keptCard ??= other;
        }
      }
      renderFooter();
      if (keptCard) save({ card: keptCard, kind: "write" });
    }
  }

  window.talkReceive = receive;
  send({ type: "load" });
})();
