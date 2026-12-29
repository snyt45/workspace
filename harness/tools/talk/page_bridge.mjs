import { existsSync, readFileSync } from "node:fs";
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

const [, , devtoolsUrl, reportFolderArgument] = process.argv;
if (!devtoolsUrl || !reportFolderArgument) {
  console.error("usage: page_bridge.mjs <devtools-url> <report-folder>");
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

function reportBaseOf(url) {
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
  const base = basename(path, ".html");
  if (!existsSync(join(reportFolder, `${base}.json`))) return null;
  return base;
}

function sendToPage(state, contextId, message) {
  if (!contextId) return;
  send("Runtime.evaluate", { expression: `window.talkReceive(${JSON.stringify(message)})`, contextId }, state.sessionId);
}

const HANDLERS = {
  load(state, base, _message, contextId) {
    const comments = unsent(
      readComments(commentsPath(reportFolder, base)),
      readReplies(repliesPath(reportFolder, base)),
    );
    sendToPage(state, contextId, { type: "comments", comments });
  },
  save(state, base, message, contextId) {
    const offered = cleanComments(message.comments);
    const replies = readReplies(repliesPath(reportFolder, base));
    const kept = unsent(offered, replies);
    const revision = { revision: message.revision };
    try {
      writeComments(commentsPath(reportFolder, base), kept);
    } catch {
      sendToPage(state, contextId, { type: "save_failed", ...revision });
      return;
    }
    sendToPage(state, contextId, { type: "saved", ...revision });
    const sent = offered.filter((comment) => !kept.includes(comment));
    if (sent.length > 0) {
      sendToPage(state, contextId, { type: "remove", comments: sent.map(({ id, text }) => ({ id, text })) });
    }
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
  };
  sessions.set(sessionId, state);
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
  const base = url ? reportBaseOf(url) : null;
  if (!base) return;
  let message;
  try {
    message = JSON.parse(params.payload);
  } catch {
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
    sessions.delete(message.params.sessionId);
  } else if (message.sessionId && message.method) {
    handleSessionEvent(message.sessionId, message.method, message.params ?? {});
  }
});
socket.addEventListener("error", () => {
  console.error("terminal-browser の操作の口につながりません");
  process.exit(1);
});
socket.addEventListener("close", () => {
  console.error("terminal-browser の操作の口が切れました");
  process.exit(1);
});

setInterval(pollReplies, POLL_MS);
