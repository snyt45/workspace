(() => {
  const OWN = ".tk-card,.tk-bar,.tk-float,script,style";
  const BLOCK = "table,ol,ul,p,pre,h1,h2,h3,blockquote,dl";
  const HIGHLIGHT = "talkComment";
  const STYLE = `
.tk-card{margin:8px 0 12px;border:1px solid var(--bd);border-left:3px solid var(--acc);border-radius:8px;background:var(--surface);padding:8px 12px;font-size:14px;display:flex;gap:12px;align-items:flex-start}
.tk-card[hidden]{display:none}
.tk-card .tk-body{flex:1;min-width:0}
.tk-card .tk-text{white-space:pre-wrap}
.tk-card .tk-quote{color:var(--muted);margin-bottom:4px;white-space:pre-wrap}
.tk-card .tk-field{min-height:52px;margin-top:4px;padding:5px 8px;background:var(--bg);border:1px solid var(--acc);border-radius:6px;white-space:pre-wrap;outline:none;caret-animation:manual}
.tk-card .tk-error{color:#f28b7d;font-size:12px;margin-top:4px}
.tk-button{cursor:pointer;color:var(--dim);font-size:12px;padding:2px 7px;border-radius:5px;border:1px solid transparent;background:transparent;font-family:inherit}
.tk-button:hover{color:var(--fg);background:var(--bd)}
.tk-button.tk-save{border-color:var(--bd)}
.tk-actions{display:flex;gap:2px;flex:none}
.tk-bar{position:absolute;display:flex;gap:6px;background:var(--surface);border:1px solid var(--acc);border-radius:8px;padding:4px 6px;z-index:9}
.tk-float{position:fixed;top:14px;right:16px;z-index:9;display:flex;flex-direction:column;align-items:flex-end;gap:8px;pointer-events:none}
.tk-float[hidden]{display:none}
.tk-pill,.tk-panel{pointer-events:auto}
.tk-pill{display:flex;align-items:center;gap:7px;height:30px;padding:0 12px;border-radius:15px;background:var(--surface);border:1px solid var(--bd);box-shadow:0 4px 14px #0008;font-size:12.5px;color:var(--fg);cursor:pointer;font-family:inherit}
.tk-pill.on{border-color:var(--acc)}
.tk-pill svg{width:14px;height:14px;stroke:var(--acc);fill:none;stroke-width:1.6}
.tk-pill b{font-variant-numeric:tabular-nums}
.tk-panel{width:320px;max-width:calc(100vw - 32px);max-height:calc(100vh - 68px);overflow-y:auto;overscroll-behavior:contain;background:var(--surface);border:1px solid var(--bd);border-radius:12px;box-shadow:0 12px 32px #000a;padding:6px;font-size:13px}
.tk-item{padding:8px 10px;border-radius:8px;position:relative;cursor:pointer}
.tk-item:hover,.tk-item.hover{background:var(--bd)}
.tk-item .tk-quote{color:var(--acc);font-size:12px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;padding-right:52px}
.tk-item .tk-text{display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden;line-height:1.55}
.tk-item .tk-button{position:absolute;top:6px;right:6px;visibility:hidden}
.tk-item:hover .tk-button,.tk-item.hover .tk-button{visibility:visible}
.tk-note{color:var(--dim);font-size:12px}
.tk-explain{border-left-color:var(--term)}
.tk-explain header{display:flex;gap:12px;align-items:baseline;color:var(--dim);font-size:12px}
.tk-explain header b{color:var(--term)}
.tk-explain .tk-status{color:var(--dim);font-size:12px}
.tk-explain .tk-question{color:var(--muted);margin-top:6px;white-space:pre-wrap}
.tk-explain .tk-answer{margin-top:4px}
.tk-explain .tk-answer>:first-child{margin-top:0}
.tk-explain .tk-answer>:last-child{margin-bottom:0}
.tk-explain .tk-answer h1,.tk-explain .tk-answer h2,.tk-explain .tk-answer h3{font-size:15px;margin:8px 0 4px}
.tk-explain .tk-answer code{background:var(--bg)}
.tk-explain .tk-answer pre{background:var(--bg);padding:6px 8px;border-radius:5px;overflow-x:auto}
::highlight(${HIGHLIGHT}){background:#e3b34150}
`;

  let marks = null;
  let ready = false;
  let style = null;
  let float = null;
  let bar = null;
  let cards = [];
  let explains = [];
  let listOpen = false;
  let observer = null;
  let revision = 0;
  const pendingOps = new Map();
  let grid = null;
  let caretField = null;
  let caretBaseMargin = 0;
  let lastCaret = "null";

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

  const sendCaret = (at) => {
    const key = at ? `${at.x},${at.y}` : "null";
    if (key === lastCaret) return;
    lastCaret = key;
    send({ type: "caret", at });
  };

  const activeCaretField = () => {
    const node = document.activeElement;
    if (!node || !node.classList?.contains("tk-field") || !node.isConnected) return null;
    return node.closest("[hidden]") ? null : node;
  };

  const collapsedRect = (node, offset) => {
    const range = document.createRange();
    range.setStart(node, offset);
    range.setEnd(node, offset);
    const rects = range.getClientRects();
    const rect = rects.length ? rects[0] : range.getBoundingClientRect();
    return rect && (rect.height > 0 || rect.width > 0) ? rect : null;
  };

  const textCaretRect = (node, offset) => {
    const collapsed = collapsedRect(node, offset);
    if (collapsed) return collapsed;
    if (offset >= node.length) return null;
    const range = document.createRange();
    range.setStart(node, offset);
    range.setEnd(node, offset + 1);
    const rect = range.getBoundingClientRect();
    return rect && (rect.height > 0 || rect.width > 0) ? rect : null;
  };

  const firstTextNode = (node) => {
    if (node.nodeType === Node.TEXT_NODE) return node;
    for (const child of node.childNodes) {
      const found = firstTextNode(child);
      if (found) return found;
    }
    return null;
  };

  const lastTextNode = (node) => {
    if (node.nodeType === Node.TEXT_NODE) return node;
    for (let index = node.childNodes.length - 1; index >= 0; index -= 1) {
      const found = lastTextNode(node.childNodes[index]);
      if (found) return found;
    }
    return null;
  };

  const fieldMetrics = (field) => {
    const box = field.getBoundingClientRect();
    const style = getComputedStyle(field);
    const lineHeight = parseFloat(style.lineHeight) || parseFloat(style.fontSize) * 1.2;
    const height = parseFloat(style.fontSize) || lineHeight;
    const left = box.left + parseFloat(style.borderLeftWidth) + parseFloat(style.paddingLeft);
    const top = box.top + parseFloat(style.borderTopWidth) + parseFloat(style.paddingTop);
    return { left, top, lineHeight, height };
  };

  const boundaryRect = (field, container, offset) => {
    if (container.nodeType === Node.TEXT_NODE) return textCaretRect(container, offset);
    if (container.nodeType !== Node.ELEMENT_NODE) return null;
    const children = [...container.childNodes];
    for (let index = offset - 1; index >= 0; index -= 1) {
      const child = children[index];
      if (child.nodeType === Node.ELEMENT_NODE && child.nodeName === "BR") {
        const { left, lineHeight, height } = fieldMetrics(field);
        const top = child.getBoundingClientRect().top + lineHeight;
        return { left, top, right: left, bottom: top + height, width: 0, height };
      }
      const text = lastTextNode(child);
      const rect = text && collapsedRect(text, text.data.length);
      if (rect) return rect;
    }
    for (let index = offset; index < children.length; index += 1) {
      const text = firstTextNode(children[index]);
      const rect = text && textCaretRect(text, 0);
      if (rect) return rect;
    }
    return null;
  };

  const caretRectOf = (field) => {
    const selection = getSelection();
    const range = selection?.rangeCount ? selection.getRangeAt(0) : null;
    if (range && field.contains(range.startContainer)) {
      const rect = boundaryRect(field, range.startContainer, range.startOffset);
      if (rect) return rect;
    }
    const { left, top, lineHeight, height } = fieldMetrics(field);
    const centeredTop = top + (lineHeight - height) / 2;
    return { left, top: centeredTop, right: left, bottom: centeredTop + height, width: 0, height };
  };

  const caretVisible = (rect) => {
    if (!rect) return false;
    const center = rect.top + rect.height / 2;
    return center >= 0 && center <= innerHeight && rect.left >= 0 && rect.left <= innerWidth;
  };

  const resetCaretField = () => {
    if (caretField) caretField.style.marginTop = "";
    caretField = null;
    caretBaseMargin = 0;
  };

  const alignCaret = (field) => {
    field.style.marginTop = `${caretBaseMargin}px`;
    let current = caretRectOf(field);
    if (!grid || !(grid.rows > 0)) return current;
    const cellHeight = innerHeight / grid.rows;
    if (!(cellHeight > 0)) return current;
    const limit = cellHeight / 2 + 1;
    for (let pass = 0; pass < 2; pass += 1) {
      const center = current.top + current.height / 2;
      const row = Math.max(0, Math.min(grid.rows - 1, Math.floor(center / cellHeight)));
      const delta = (row + 0.5) * cellHeight - center;
      if (Math.abs(delta) < 0.05) break;
      const applied = (parseFloat(field.style.marginTop) || 0) - caretBaseMargin;
      const next = Math.max(-limit, Math.min(limit, applied + delta));
      if (Math.abs(next - applied) < 0.01) break;
      field.style.marginTop = `${caretBaseMargin + next}px`;
      current = caretRectOf(field);
    }
    return current;
  };

  function updateCaret() {
    const field = activeCaretField();
    if (field !== caretField) {
      resetCaretField();
      if (field) {
        caretField = field;
        caretBaseMargin = parseFloat(getComputedStyle(field).marginTop) || 0;
      }
    }
    if (!field) {
      sendCaret(null);
      return;
    }
    let rect = caretRectOf(field);
    if (!caretVisible(rect)) {
      sendCaret(null);
      return;
    }
    rect = alignCaret(field);
    if (!caretVisible(rect)) {
      sendCaret(null);
      return;
    }
    sendCaret({ x: rect.left / innerWidth, y: (rect.top + rect.height / 2) / innerHeight });
  }

  const leaveCaret = () => {
    resetCaretField();
    sendCaret(null);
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
    return { start, end, quote, ranges };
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
    document.body.append(card);
  }

  function inHiddenTable(card) {
    const section = card.el.closest(".talk-choice");
    return Boolean(section?.hidden);
  }

  function newId() {
    const taken = new Set([...cards, ...explains].map((card) => card.id));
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
      card.bodyEl.append(card.errorEl);
    } else if (!failed && card.errorEl) {
      card.errorEl.remove();
      card.errorEl = null;
    }
  }

  function renderCard(card) {
    card.el.replaceChildren();
    card.errorEl = null;
    const body = el("div", "tk-body");
    card.bodyEl = body;
    if (card.missing) body.append(el("div", "tk-quote", card.quote));
    if (card.writing) {
      const field = el("div", "tk-field");
      field.contentEditable = "plaintext-only";
      field.textContent = card.text;
      field.addEventListener("input", () => {
        card.text = field.innerText;
        renderFloat();
        save({ kind: "write", cards: [card] });
      });
      body.append(field);
      card.field = field;
    } else {
      card.field = null;
      body.append(el("div", "tk-text", card.text));
    }
    card.el.append(body);
    const actions = el("div", "tk-actions");
    if (card.writing) {
      const saveButton = button("Save", () => decide(card));
      saveButton.classList.add("tk-save");
      actions.append(saveButton);
    } else {
      actions.append(button("Edit", () => edit(card)), button("Delete", () => removeCard(card, { notify: true })));
    }
    card.el.append(actions);
    if (card.saveFailed) showSaveError(card, true);
  }

  function focusField(card) {
    const field = card.field;
    if (!field) return;
    field.focus();
    const selection = getSelection();
    if (selection) {
      const range = document.createRange();
      range.selectNodeContents(field);
      range.collapse(false);
      selection.removeAllRanges();
      selection.addRange(range);
    }
    updateCaret();
  }

  function attachCard(card) {
    if (marks) for (const range of card.ranges) marks.add(range);
    if (card.ranges.length > 0) {
      const { block, section } = anchorOfNode(card.ranges.at(-1).endContainer);
      placeCard(card.el, block, section);
    } else {
      document.body.append(card.el);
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
      bodyEl: null,
      el: el("div", "tk-card"),
    };
    card.el.dataset.id = card.id;
    cards.push(card);
    attachCard(card);
    renderCard(card);
    return card;
  }

  function save(operation) {
    revision += 1;
    pendingOps.set(revision, operation);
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
    renderFloat();
  }

  function removeCard(card, { notify = true } = {}) {
    for (const range of card.ranges) marks?.delete(range);
    card.el.remove();
    cards = cards.filter((other) => other !== card);
    renderFloat();
    if (notify) save({ kind: "delete", cards: [card] });
    updateCaret();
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
    renderFloat();
    save({ kind: "decide", cards: [card] });
    updateCaret();
  }

  function renderFloat() {
    if (!float) return;
    const shown = comments();
    float.replaceChildren();
    if (shown.length === 0) {
      float.hidden = true;
      listOpen = false;
      return;
    }
    float.hidden = false;
    const pill = el("button", `tk-pill${listOpen ? " on" : ""}`);
    pill.type = "button";
    pill.innerHTML = `<svg viewBox="0 0 16 16"><path d="M2.5 3.5h11v7.5h-6l-3 2.5v-2.5h-2z" stroke-linejoin="round"/></svg><b>${shown.length}</b>`;
    pill.addEventListener("click", (event) => {
      event.preventDefault();
      listOpen = !listOpen;
      renderFloat();
    });
    float.append(pill);
    if (!listOpen) return;
    const panel = el("div", "tk-panel");
    for (const card of shown) {
      const item = el("div", "tk-item");
      item.append(el("div", "tk-quote", card.quote.replace(/\s+/g, " ")));
      item.append(el("div", "tk-text", card.text));
      if (inHiddenTable(card)) {
        item.append(el("div", "tk-note", "別の質問の表にあります"));
      } else {
        item.addEventListener("click", () => {
          card.el.scrollIntoView({ block: "center" });
          listOpen = false;
          renderFloat();
        });
      }
      const remove = button("Delete", (event) => {
        event.stopPropagation();
        removeCard(card, { notify: true });
      });
      item.append(remove);
      item.addEventListener("mouseenter", () => item.classList.add("hover"));
      item.addEventListener("mouseleave", () => item.classList.remove("hover"));
      panel.append(item);
    }
    float.append(panel);
  }

  function syncTables() {
    for (const card of cards) card.el.hidden = inHiddenTable(card);
    for (const card of explains) card.el.hidden = inHiddenTable(card);
    if (listOpen) renderFloat();
    updateCaret();
  }

  function hideBar() {
    bar?.remove();
    bar = null;
  }

  function showBar(spot) {
    const rect = spot.ranges[0].getBoundingClientRect();
    const bodyRect = document.body.getBoundingClientRect();
    bar = el("div", "tk-bar");
    bar.append(button("Comment", () => openComment(spot)), button("Explain", () => openExplain(spot)));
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

  function renderExplain(card) {
    card.el.replaceChildren();
    card.field = null;
    const body = el("div", "tk-body");
    const header = el("header");
    header.append(el("b", "", "Explain"));
    if (card.status === "waiting") header.append(el("span", "tk-status", "答えを待っています…"));
    body.append(header);
    for (const turn of card.turns) {
      if (turn.question !== null) body.append(el("div", "tk-question", `✦ ${turn.question}`));
      if (turn.html !== null) {
        const answer = el("div", "tk-answer");
        answer.innerHTML = turn.html;
        body.append(answer);
      }
      if (turn.state === "failed") body.append(el("div", "tk-error", turn.reason));
    }
    if (card.writing) {
      const field = el("div", "tk-field");
      field.contentEditable = "plaintext-only";
      field.textContent = card.draft;
      field.addEventListener("input", () => {
        card.draft = field.innerText;
      });
      body.append(field);
      card.field = field;
    }
    card.el.append(body);
    const actions = el("div", "tk-actions");
    if (card.writing) {
      actions.append(button("Ask", () => submitQuestion(card)));
    } else if (card.status !== "waiting" && card.canFollowUp) {
      actions.append(button("Ask more", () => followUp(card)));
    }
    if (!card.writing && card.turns.some((turn) => turn.text !== null)) {
      actions.append(button("Comment", () => toComment(card)));
    }
    actions.append(button("Close", () => closeExplain(card)));
    card.el.append(actions);
  }

  function openExplain(spot) {
    hideBar();
    getSelection()?.removeAllRanges();
    const card = {
      id: newId(),
      quote: spot.quote,
      start: spot.start,
      end: spot.end,
      ranges: spot.ranges,
      turns: [],
      status: "waiting",
      writing: false,
      draft: "",
      canFollowUp: false,
      field: null,
      el: el("div", "tk-card tk-explain"),
    };
    card.el.dataset.id = card.id;
    explains.push(card);
    const { block, section } = anchorOfNode(card.ranges.at(-1).endContainer);
    placeCard(card.el, block, section);
    card.el.hidden = inHiddenTable(card);
    startTurn(card, null);
    send({ type: "explain", cardId: card.id, quote: card.quote });
  }

  function startTurn(card, question) {
    card.turns.push({ question, html: null, text: null, state: "waiting", reason: null });
    card.status = "waiting";
    renderExplain(card);
  }

  function followUp(card) {
    card.writing = true;
    renderExplain(card);
    focusField(card);
  }

  function submitQuestion(card) {
    const question = (card.field ? card.field.innerText : card.draft).trim();
    if (!question) return;
    card.writing = false;
    card.draft = "";
    startTurn(card, question);
    send({ type: "explain_ask", cardId: card.id, question });
  }

  function toComment(card) {
    const last = [...card.turns].reverse().find((turn) => turn.text !== null);
    if (!last) return;
    const text = `説明「${last.text}」について: `;
    const ranges = rangesFromOffsets(card.start, card.end, textNodes());
    const comment = addCard({ quote: card.quote, start: card.start, end: card.end, text, ranges, writing: true });
    renderFloat();
    save({ kind: "write", cards: [comment] });
    focusField(comment);
  }

  function closeExplain(card) {
    card.el.remove();
    explains = explains.filter((other) => other !== card);
    send({ type: "close_explain", cardId: card.id });
  }

  function onMouseUp(event) {
    if (event.target?.closest?.(OWN)) return;
    hideBar();
    const spot = picked();
    if (spot) showBar(spot);
  }

  function onDocumentClick(event) {
    if (!listOpen) return;
    if (event.target?.closest?.(".tk-float")) return;
    listOpen = false;
    renderFloat();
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
    float = el("div", "tk-float");
    float.hidden = true;
    document.body.append(float);
    addEventListener("mouseup", onMouseUp, true);
    addEventListener("hashchange", syncTables);
    document.addEventListener("click", onDocumentClick, true);
    for (const name of ["focusin", "focusout", "input", "resize"]) addEventListener(name, updateCaret, true);
    addEventListener("scroll", updateCaret, true);
    addEventListener("blur", leaveCaret);
    document.addEventListener("selectionchange", updateCaret);
    document.addEventListener("visibilitychange", () => (document.hidden ? leaveCaret() : updateCaret()));
    setInterval(() => {
      if (caretField) updateCaret();
    }, 100);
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
      renderFloat();
    } else if (message.type === "caret_grid") {
      if (Number.isInteger(message.rows) && message.rows > 0 && Number.isInteger(message.cols) && message.cols > 0) {
        grid = { rows: message.rows, cols: message.cols };
        lastCaret = "null";
      }
    } else if (message.type === "saved") {
      const operation = takeOperation(message);
      if (!operation) return;
      for (const card of operation.cards) {
        if (cards.includes(card)) showSaveError(card, false);
      }
    } else if (message.type === "save_failed") {
      const operation = takeOperation(message);
      if (!operation) return;
      if (operation.kind === "delete") {
        for (const card of operation.cards) restoreRemoved(card);
      } else if (operation.kind === "decide") {
        for (const card of operation.cards) {
          if (!cards.includes(card)) continue;
          card.writing = true;
          card.saveFailed = true;
          renderCard(card);
        }
        renderFloat();
      } else {
        for (const card of operation.cards) {
          if (cards.includes(card)) showSaveError(card, true);
        }
      }
    } else if (message.type === "remove") {
      const kept = [];
      for (const sent of message.comments ?? []) {
        const card = cards.find((it) => it.id === sent.id && it.text === sent.text);
        if (card) {
          removeCard(card, { notify: false });
        } else {
          const other = cards.find((it) => it.id === sent.id);
          if (other && !kept.includes(other)) kept.push(other);
        }
      }
      renderFloat();
      if (kept.length > 0) save({ kind: "write", cards: kept });
    } else if (message.type === "explain_answer" || message.type === "explain_error") {
      const card = explains.find((it) => it.id === message.cardId);
      if (!card) return;
      const turn = [...card.turns].reverse().find((it) => it.state === "waiting");
      if (!turn) return;
      card.canFollowUp = Boolean(message.canFollowUp);
      if (message.type === "explain_answer") {
        turn.state = "done";
        turn.html = String(message.html ?? "");
        turn.text = String(message.text ?? "");
      } else {
        turn.state = "failed";
        turn.reason = String(message.reason ?? "");
      }
      card.status = card.turns.some((it) => it.state === "waiting") ? "waiting" : "answered";
      renderExplain(card);
    }
    updateCaret();
  }

  window.talkReceive = receive;
  send({ type: "load" });
})();
