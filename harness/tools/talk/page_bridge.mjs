import { closeSync, existsSync, openSync, readFileSync, writeSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  cleanComments,
  commentsPath,
  isSent,
  readComments,
  readReplies,
  repliesPath,
  unsent,
  writeComments,
} from "./comment_store.mjs";
import { Explainer, TIMEOUT_MS } from "./explain.mjs";

const [, , devtoolsUrl, reportFolderArgument, modulesArgument] = process.argv;
if (!devtoolsUrl || !reportFolderArgument || !modulesArgument) {
  console.error("usage: page_bridge.mjs <devtools-url> <report-folder> <modules>");
  process.exit(1);
}
const reportFolder = resolve(reportFolderArgument);
const WORLD = "talk-comments";
const BINDING = "talkSend";
const POLL_MS = 250;
const PAGE_SCRIPT = readFileSync(join(dirname(fileURLToPath(import.meta.url)), "comment_page.js"), "utf8");

const sessions = new Map();
let nextId = 0;
const pending = new Map();
const explainer = new Explainer({
  folder: reportFolder,
  modules: modulesArgument,
  timeoutMs: Number(process.env.TALK_EXPLAIN_TIMEOUT_MS) || TIMEOUT_MS,
});

const socket = new WebSocket(devtoolsUrl);

function send(method, params = {}, sessionId) {
  socket.send(JSON.stringify({ id: ++nextId, method, params, ...(sessionId ? { sessionId } : {}) }));
}

function call(method, params = {}, sessionId) {
  return new Promise((resolveCall) => {
    const id = ++nextId;
    pending.set(id, resolveCall);
    socket.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
  });
}

function pageNameOf(url) {
  let parsed;
  try {
    parsed = new URL(url);
  } catch {
    return null;
  }
  if (parsed.protocol !== "file:") return null;
  let path;
  try {
    path = decodeURIComponent(parsed.pathname);
  } catch {
    return null;
  }
  if (dirname(path) !== reportFolder) return null;
  if (!path.endsWith(".html")) return null;
  return basename(path, ".html");
}

const hasReport = (base) => existsSync(join(reportFolder, `${base}.json`));

function reportBaseOf(url) {
  const base = pageNameOf(url);
  return base && hasReport(base) ? base : null;
}

function sendToPage(state, contextId, message) {
  if (!contextId) return;
  send("Runtime.evaluate", { expression: `window.talkReceive(${JSON.stringify(message)})`, contextId }, state.sessionId);
}

const TTY = "/dev/tty";
const CARET_MS = 50;
let tty = undefined;

function terminalFd() {
  if (tty !== undefined) return tty;
  try {
    tty = openSync(TTY, "w");
  } catch {
    tty = null;
  }
  return tty;
}

function terminalSize() {
  if (terminalFd() === null) return null;
  try {
    const [rows, cols] = execFileSync("stty", ["-f", TTY, "size"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] })
      .trim().split(/\s+/).map(Number);
    return Number.isInteger(rows) && rows > 0 && Number.isInteger(cols) && cols > 0 ? { rows, cols } : null;
  } catch {
    return null;
  }
}

function stopCaret(state) {
  if (state.caretTimer) {
    clearInterval(state.caretTimer);
    state.caretTimer = null;
  }
}

function stopOtherCarets(keep) {
  for (const state of sessions.values()) {
    if (state !== keep) stopCaret(state);
  }
}

function validCaret(at) {
  return at !== null && typeof at === "object" &&
    typeof at.x === "number" && Number.isFinite(at.x) && at.x >= 0 && at.x <= 1 &&
    typeof at.y === "number" && Number.isFinite(at.y) && at.y >= 0 && at.y <= 1;
}

function caretCell(size, at) {
  const row = Math.max(1, Math.min(size.rows, Math.floor(at.y * size.rows) + 1));
  const column = Math.min(size.cols, Math.max(0, Math.round(at.x * size.cols)) + 1);
  return { row, column };
}

function sendGrid(state, contextId, size) {
  const key = `${size.rows}x${size.cols}`;
  if (state.grid === key) return false;
  state.grid = key;
  sendToPage(state, contextId, { type: "caret_grid", rows: size.rows, cols: size.cols });
  return true;
}

function writeCaret(state, place) {
  const fd = terminalFd();
  if (fd === null) return stopCaret(state);
  try {
    writeSync(fd, `\x1b[${place.row};${place.column}H`);
  } catch {
    stopCaret(state);
  }
}

const HANDLERS = {
  load(state, base, _message, contextId) {
    const comments = unsent(
      readComments(commentsPath(reportFolder, base)),
      readReplies(repliesPath(reportFolder, base)),
    );
    sendToPage(state, contextId, { type: "comments", comments });
    const size = terminalSize();
    if (size) sendGrid(state, contextId, size);
  },
  save(state, base, message, contextId) {
    const offered = cleanComments(message.comments);
    const replies = readReplies(repliesPath(reportFolder, base));
    const kept = unsent(offered, replies);
    try {
      writeComments(commentsPath(reportFolder, base), kept);
    } catch {
      sendToPage(state, contextId, { type: "save_failed", revision: message.revision });
      return;
    }
    sendToPage(state, contextId, { type: "saved", revision: message.revision });
    const sent = offered.filter((comment) => !kept.includes(comment));
    if (sent.length > 0) {
      sendToPage(state, contextId, { type: "remove", comments: sent.map(({ id, text }) => ({ id, text })) });
    }
  },
  caret(state, _base, message, contextId) {
    stopCaret(state);
    stopOtherCarets(state);
    const size = terminalSize();
    if (!validCaret(message.at) || !size) return;
    if (sendGrid(state, contextId, size)) return;
    const place = caretCell(size, message.at);
    writeCaret(state, place);
    state.caretTimer = setInterval(() => writeCaret(state, place), CARET_MS);
  },
  explain(state, base, message, contextId) {
    if (typeof message.cardId !== "string" || typeof message.quote !== "string" || message.quote.trim() === "") return;
    explainer.explain(message.cardId, base, message.quote, (reply) => sendToPage(state, contextId, reply), state);
  },
  explain_ask(state, base, message, contextId) {
    if (typeof message.cardId !== "string" || typeof message.question !== "string" || message.question.trim() === "") return;
    explainer.ask(message.cardId, message.question, (reply) => sendToPage(state, contextId, reply));
  },
  close_explain(state, base, message) {
    if (typeof message.cardId !== "string") return;
    explainer.close(message.cardId);
  },
};

async function attach({ sessionId, targetInfo }) {
  if (targetInfo.type !== "page") return;
  const state = {
    sessionId,
    mainFrameId: null,
    urls: new Map(),
    contexts: new Map(),
    pageContextId: null,
    base: null,
    caretTimer: null,
    grid: null,
  };
  sessions.set(sessionId, state);
  stopOtherCarets(state);
  send("Runtime.enable", {}, sessionId);
  send("Page.enable", {}, sessionId);
  const tree = await call("Page.getFrameTree", {}, sessionId);
  const frame = tree?.frameTree?.frame;
  if (frame) {
    state.mainFrameId = frame.id;
    state.urls.set(frame.id, frame.url);
  }
  send("Runtime.addBinding", { name: BINDING, executionContextName: WORLD }, sessionId);
  send("Page.addScriptToEvaluateOnNewDocument", { source: PAGE_SCRIPT, worldName: WORLD, runImmediately: true }, sessionId);
}

function handlePageMessage(state, params) {
  if (params.name !== BINDING) return;
  const frameId = state.contexts.get(params.executionContextId);
  const url = frameId ? state.urls.get(frameId) : null;
  const base = url ? pageNameOf(url) : null;
  let message;
  try {
    message = JSON.parse(params.payload);
  } catch {
    message = null;
  }
  if (!base || !hasReport(base)) {
    stopCaret(state);
    state.grid = null;
    if (base && message?.type === "save") {
      sendToPage(state, params.executionContextId, { type: "save_failed", revision: message.revision });
    }
    return;
  }
  if (message === null || typeof message !== "object") return;
  state.pageContextId = params.executionContextId;
  state.base = base;
  HANDLERS[message.type]?.(state, base, message, params.executionContextId);
}

function handleSessionEvent(sessionId, method, params) {
  const state = sessions.get(sessionId);
  if (!state) return;
  if (method === "Runtime.executionContextCreated") {
    const { id, auxData } = params.context;
    if (auxData?.frameId) state.contexts.set(id, auxData.frameId);
  } else if (method === "Runtime.executionContextDestroyed") {
    state.contexts.delete(params.executionContextId);
  } else if (method === "Runtime.executionContextsCleared") {
    state.contexts.clear();
  } else if (method === "Page.frameNavigated") {
    const frame = params.frame;
    state.urls.set(frame.id, frame.url);
    if (!frame.parentId) {
      state.mainFrameId = frame.id;
      state.pageContextId = null;
      state.base = null;
      explainer.stopOwner(state);
      stopCaret(state);
      state.grid = null;
    }
  } else if (method === "Page.navigatedWithinDocument") {
    state.urls.set(params.frameId, params.url);
  } else if (method === "Runtime.bindingCalled") {
    handlePageMessage(state, params);
  }
}

function pollReplies() {
  for (const state of sessions.values()) {
    if (!state.pageContextId || !state.base) continue;
    const url = state.urls.get(state.mainFrameId);
    const base = url ? reportBaseOf(url) : null;
    if (base !== state.base) continue;
    const file = commentsPath(reportFolder, base);
    const comments = readComments(file);
    if (comments.length === 0) continue;
    const replies = readReplies(repliesPath(reportFolder, base));
    const sent = comments.filter((comment) => isSent(comment, replies));
    if (sent.length === 0) continue;
    try {
      writeComments(file, comments.filter((comment) => !sent.includes(comment)));
    } catch {
      continue;
    }
    sendToPage(state, state.pageContextId, { type: "remove", comments: sent.map(({ id, text }) => ({ id, text })) });
  }
}

socket.addEventListener("open", () => {
  send("Target.setAutoAttach", { autoAttach: true, waitForDebuggerOnStart: false, flatten: true });
});
socket.addEventListener("message", ({ data }) => {
  const message = JSON.parse(data);
  if (message.id && pending.has(message.id)) {
    pending.get(message.id)(message.result ?? {});
    pending.delete(message.id);
    return;
  }
  if (message.method === "Target.attachedToTarget") {
    attach(message.params);
  } else if (message.method === "Target.detachedFromTarget") {
    const state = sessions.get(message.params.sessionId);
    if (state) {
      sessions.delete(message.params.sessionId);
      explainer.stopOwner(state);
      stopCaret(state);
    }
  } else if (message.sessionId && message.method) {
    handleSessionEvent(message.sessionId, message.method, message.params ?? {});
  }
});
let shuttingDown = false;
async function shutdown(code) {
  if (shuttingDown) return;
  shuttingDown = true;
  for (const state of sessions.values()) stopCaret(state);
  if (tty !== undefined && tty !== null) {
    try {
      closeSync(tty);
    } catch {}
  }
  await explainer.stopAll();
  explainer.removeFolder();
  process.exit(code);
}
process.on("SIGTERM", () => shutdown(0));
process.on("SIGINT", () => shutdown(0));
process.on("SIGHUP", () => shutdown(0));
socket.addEventListener("error", () => {
  console.error("terminal-browser の操作の口につながりません");
  shutdown(1);
});
socket.addEventListener("close", () => {
  console.error("terminal-browser の操作の口が切れました");
  shutdown(1);
});

setInterval(pollReplies, POLL_MS);
