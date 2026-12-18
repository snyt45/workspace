import { appendFileSync } from "node:fs";
import net from "node:net";

const record = (destination) => appendFileSync(process.env.FAKE_NETWORK_LOG, `${destination}\n`);

globalThis.fetch = async (url) => {
  record(url);
  return new Response("png", { headers: { "content-type": "image/png" } });
};
net.Socket.prototype.connect = function (destination) {
  record(JSON.stringify(destination));
  throw new Error("the examples have no network");
};
