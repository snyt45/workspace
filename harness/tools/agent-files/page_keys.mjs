import { execFile } from "node:child_process";

const WORLD = "agent-files";
const BINDING = "agentFilesOpen";
const LISTENER = `if (!window.agentFilesListening) {
  window.agentFilesListening = true;
  addEventListener("keydown", (event) => {
    if (!event.isTrusted || !event.ctrlKey || event.metaKey || event.altKey || event.shiftKey || event.key !== "o") return;
    event.preventDefault();
    ${BINDING}(location.href);
  }, true);
}`;

const socket = new WebSocket(process.argv[2]);
let id = 0;
const send = (method, params = {}, sessionId) => socket.send(JSON.stringify({ id: ++id, method, params, sessionId }));

const listen = (session) => {
  send("Runtime.enable", {}, session);
  send("Page.enable", {}, session);
  send("Runtime.addBinding", { name: BINDING, executionContextName: WORLD }, session);
  send("Page.addScriptToEvaluateOnNewDocument", { source: LISTENER, worldName: WORLD, runImmediately: true }, session);
};

const openInBrowser = (url) =>
  execFile("open", [url], (error) => {
    if (error) console.error(`ブラウザで開けません: ${url}`);
  });

socket.addEventListener("open", () => send("Target.setAutoAttach", { autoAttach: true, waitForDebuggerOnStart: false, flatten: true }));
socket.addEventListener("message", ({ data }) => {
  const { method, params, sessionId, error } = JSON.parse(data);
  if (error) console.error(`ページにキーを足せません: ${error.message}`);
  if (method === "Target.attachedToTarget" && params.targetInfo.type === "page") listen(params.sessionId);
  if (method === "Runtime.bindingCalled" && params.name === BINDING && /^(file|https?):/.test(params.payload)) openInBrowser(params.payload);
});
socket.addEventListener("error", () => console.error("terminal-browser の操作の口につながりません"));
socket.addEventListener("close", () => {
  console.error("terminal-browser の操作の口が切れました");
  process.exit(1);
});
