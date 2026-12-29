import { spawn } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { markdownToHtml } from "./markdown.mjs";

const CUT = 60000;
export const TIMEOUT_MS = 120000;
const TASK = "選んだ所を説明してください。何をしていて、なぜそう書かれているか。";
const RULES =
  "日本語の Markdown で、聞かれたことだけに答える。答えは報告のページの小さなカードで読む。何も変更しない。報告に書かれていない事を聞かれたら、報告には無いと伝え、想像で埋めない。";
const COMMAND = [
  "-p", "--safe-mode", "--strict-mcp-config",
  "--model", "sonnet", "--effort", "low",
  "--tools", "", "--output-format", "json",
];

function cutReport(report) {
  const letters = [...report];
  return letters.length > CUT ? `${letters.slice(0, CUT).join("")}\n...（ここで切った）` : report;
}

export function buildPrompt(quote, report) {
  return [TASK, RULES, "# 選んだ所", quote, "# 報告", cutReport(report)].join("\n\n");
}

export function reportText(folder, base) {
  try {
    return readFileSync(join(folder, `${base}.md`), "utf8");
  } catch {}
  try {
    const fields = JSON.parse(readFileSync(join(folder, `${base}.json`), "utf8"));
    return [`# ${fields.title}`, fields.body].filter((part) => part).join("\n\n");
  } catch (error) {
    throw new Error(`報告を読めません: ${String(error.message).split("\n")[0]}`);
  }
}

function replyOf(code, out, err) {
  let said = null;
  try {
    said = JSON.parse(out);
  } catch {}
  if (!said || typeof said !== "object" || Array.isArray(said)) said = { is_error: true, result: err !== "" ? err : out };
  if (code !== 0 || said.is_error) {
    const reason = String(said.result ?? "").trim();
    return { reason: `claude が失敗しました: ${reason.split("\n")[0] ?? ""}` };
  }
  return { answer: String(said.result ?? "").trim(), sessionId: said.session_id ?? null };
}

function signal(child, name) {
  if (!child?.pid || child.exitCode !== null || child.signalCode !== null) return;
  try {
    process.kill(-child.pid, name);
  } catch {
    try {
      child.kill(name);
    } catch {}
  }
}

export class Explainer {
  constructor({ folder, modules, timeoutMs = TIMEOUT_MS, spawnClaude = spawn }) {
    this.folder = folder;
    this.modules = modules;
    this.timeoutMs = timeoutMs;
    this.spawnClaude = spawnClaude;
    this.sessions = new Map();
    this.children = new Set();
  }

  explain(cardId, base, quote, reply, owner = null) {
    this.close(cardId);
    const session = { sessionId: null, request: null, reply, owner };
    this.sessions.set(cardId, session);
    let report;
    try {
      report = reportText(this.folder, base);
    } catch (error) {
      this.fail(session, cardId, String(error.message).split("\n")[0]);
      return;
    }
    this.sendRequest(cardId, session, buildPrompt(quote, report), false);
  }

  ask(cardId, question, reply) {
    const session = this.sessions.get(cardId);
    if (!session) {
      reply({ type: "explain_error", cardId, reason: "前の会話がありません", canFollowUp: false });
      return;
    }
    if (session.request) return;
    if (!session.sessionId) {
      this.fail(session, cardId, "前の会話がありません");
      return;
    }
    this.sendRequest(cardId, session, question, true);
  }

  stopOwner(owner) {
    for (const [cardId, session] of [...this.sessions]) {
      if (session.owner !== owner) continue;
      this.sessions.delete(cardId);
      this.stopRequest(session);
    }
  }

  close(cardId) {
    const session = this.sessions.get(cardId);
    if (!session) return;
    this.sessions.delete(cardId);
    this.stopRequest(session);
  }

  async stopAll() {
    const children = [...this.children];
    for (const session of this.sessions.values()) this.stopRequest(session);
    this.sessions.clear();
    if (children.length === 0) return;
    const exited = children.map((child) => (child.exitCode !== null || child.signalCode !== null ? null : new Promise((done) => child.once("close", done))));
    await Promise.race([Promise.all(exited), new Promise((done) => setTimeout(done, 1000))]);
    for (const child of children) signal(child, "SIGKILL");
  }

  sendRequest(cardId, session, prompt, resume) {
    const args = resume ? [...COMMAND, "--resume", session.sessionId] : [...COMMAND];
    let child;
    try {
      child = this.spawnClaude("claude", args, { cwd: this.emptyCwd(), stdio: ["pipe", "pipe", "pipe"], detached: true });
    } catch (error) {
      this.fail(session, cardId, `claude を始められません: ${error.message}`);
      return;
    }
    const request = { child, timer: null, settled: false };
    session.request = request;
    this.children.add(child);
    const out = [];
    const err = [];
    child.stdout?.on("data", (chunk) => out.push(chunk));
    child.stderr?.on("data", (chunk) => err.push(chunk));
    child.on("error", (error) => {
      this.children.delete(child);
      if (request.settled) return;
      request.settled = true;
      clearTimeout(request.timer);
      if (session.request === request) session.request = null;
      this.fail(session, cardId, error.code === "ENOENT" ? "claude が見つかりません" : `claude を始められません: ${error.message}`);
    });
    child.on("close", (code) => {
      this.children.delete(child);
      if (request.settled) return;
      request.settled = true;
      clearTimeout(request.timer);
      if (session.request === request) session.request = null;
      this.reply(cardId, session, replyOf(code, Buffer.concat(out).toString("utf8"), Buffer.concat(err).toString("utf8")));
    });
    request.timer = setTimeout(() => {
      if (request.settled) return;
      request.settled = true;
      if (session.request === request) session.request = null;
      this.stopChild(child);
      this.fail(session, cardId, "時間切れになりました");
    }, this.timeoutMs);
    child.stdin?.on("error", () => {});
    child.stdin?.end(prompt);
  }

  async reply(cardId, session, result) {
    if (this.sessions.get(cardId) !== session) return;
    if (result.reason) {
      this.fail(session, cardId, result.reason);
      return;
    }
    session.sessionId = result.sessionId || session.sessionId;
    let html;
    try {
      html = await markdownToHtml(result.answer, this.modules);
    } catch (error) {
      session.reply?.({ type: "explain_error", cardId, reason: `答えを表示できません: ${String(error.message).split("\n")[0]}`, canFollowUp: Boolean(session.sessionId) });
      return;
    }
    if (this.sessions.get(cardId) !== session) return;
    session.reply?.({ type: "explain_answer", cardId, html, text: result.answer, canFollowUp: Boolean(session.sessionId) });
  }

  fail(session, cardId, reason) {
    session.reply?.({ type: "explain_error", cardId, reason, canFollowUp: Boolean(session.sessionId) });
  }

  stopRequest(session) {
    const request = session.request;
    if (!request) return;
    session.request = null;
    request.settled = true;
    clearTimeout(request.timer);
    this.stopChild(request.child);
  }

  stopChild(child) {
    signal(child, "SIGTERM");
    const timer = setTimeout(() => signal(child, "SIGKILL"), 1000);
    timer.unref?.();
  }

  emptyCwd() {
    if (!this.emptyFolder) {
      this.emptyFolder = mkdtempSync(join(tmpdir(), "talk-explain-"));
      process.once("exit", () => this.removeFolder());
    }
    return this.emptyFolder;
  }

  removeFolder() {
    if (this.emptyFolder) rmSync(this.emptyFolder, { recursive: true, force: true });
  }
}
