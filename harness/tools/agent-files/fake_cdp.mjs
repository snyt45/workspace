import { appendFileSync, existsSync, readFileSync, rmSync } from "node:fs";

const { FAKE_CDP_LOG: log, FAKE_CDP_PRESS: press } = process.env;

globalThis.WebSocket = class {
  listeners = {};

  constructor() {
    setImmediate(() => this.listeners.open());
    setInterval(() => {
      if (!existsSync(press)) return;
      const payload = readFileSync(press, "utf8");
      rmSync(press);
      if (payload === "drop") this.listeners.close();
      else this.receive("Runtime.bindingCalled", { name: "agentFilesOpen", payload });
    }, 20);
  }

  addEventListener(name, listener) {
    this.listeners[name] = listener;
  }

  send(text) {
    appendFileSync(log, `${text}\n`);
    if (JSON.parse(text).method === "Target.setAutoAttach") this.receive("Target.attachedToTarget", { sessionId: "S1", targetInfo: { type: "page" } });
  }

  receive(method, params) {
    this.listeners.message({ data: JSON.stringify({ method, params }) });
  }
};
