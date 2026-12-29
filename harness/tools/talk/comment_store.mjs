import { readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { basename, dirname, join } from "node:path";

export const commentsPath = (folder, reportName) => join(folder, `${reportName}.comments.json`);
export const repliesPath = (folder, reportName) => join(folder, `${reportName}.replies.json`);

const FIELDS = ["id", "quote", "start", "end", "text"];

function isComment(value) {
  return value !== null && typeof value === "object" &&
    typeof value.id === "string" &&
    typeof value.quote === "string" &&
    typeof value.start === "number" && Number.isFinite(value.start) &&
    typeof value.end === "number" && Number.isFinite(value.end) &&
    typeof value.text === "string";
}

function pick(comment) {
  return Object.fromEntries(FIELDS.map((field) => [field, comment[field]]));
}

export function cleanComments(value) {
  if (!Array.isArray(value)) return [];
  return value.filter(isComment).map(pick);
}

export function readComments(path) {
  try {
    return cleanComments(JSON.parse(readFileSync(path, "utf8")));
  } catch {
    return [];
  }
}

export function readReplies(path) {
  try {
    const parsed = JSON.parse(readFileSync(path, "utf8"));
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

export function isSent(comment, replies) {
  return replies.some((reply) =>
    Array.isArray(reply?.comments) &&
    reply.comments.some((sent) => sent?.id === comment.id && sent?.text === comment.text)
  );
}

export function unsent(comments, replies) {
  return comments.filter((comment) => !isSent(comment, replies));
}

export function writeComments(path, comments) {
  const sorted = [...cleanComments(comments)].sort((left, right) => left.start - right.start);
  const temporary = join(dirname(path), `.${basename(path)}.${process.pid}.tmp`);
  try {
    writeFileSync(temporary, JSON.stringify(sorted));
    renameSync(temporary, path);
  } catch (error) {
    rmSync(temporary, { force: true });
    throw error;
  }
}
