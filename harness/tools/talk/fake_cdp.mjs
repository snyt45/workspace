import { appendFileSync, existsSync, readFileSync, rmSync } from "node:fs";
import { join } from "node:path";

const folder = process.env.FAKE_CDP_DIR;
const log = (entry) => appendFileSync(join(folder, "log"), `${JSON.stringify(entry)}\n`);
const queueFile = process.env.FAKE_CDP_QUEUE ?? join(folder, "queue");
const url = process.env.FAKE_CDP_URL ?? "about:blank";

globalThis.WebSocket = class {
  listeners = {};

  constructor() {
    setImmediate(() => this.listeners.open?.());
    this.timer = setInterval(() => this.drain(), 10);
  }

  addEventListener(name, listener) {
    this.listeners[name] = listener;
  }

  send(text) {
    const message = JSON.parse(text);
    log(message);
    if (message.method === "Target.setAutoAttach") {
      this.receive({
        method: "Target.attachedToTarget",
        params: { sessionId: "S1", targetInfo: { type: "page", targetId: "T1", url } },
      });
    } else if (message.method === "Page.getFrameTree") {
      this.reply(message, { frameTree: { frame: { id: "F1", url } } });
    } else if (message.method === "Runtime.evaluate") {
      this.reply(message, { result: { type: "undefined" } });
    }
  }

  reply(message, result) {
    this.listeners.message?.({
      data: JSON.stringify({ id: message.id, ...(message.sessionId ? { sessionId: message.sessionId } : {}), result }),
    });
  }

  receive(event) {
    this.listeners.message?.({ data: JSON.stringify(event) });
  }

  drain() {
    if (!existsSync(queueFile)) return;
    let text;
    try {
      text = readFileSync(queueFile, "utf8");
      rmSync(queueFile);
    } catch {
      return;
    }
    for (const line of text.split("\n").filter(Boolean)) this.receive(JSON.parse(line));
  }
};
