# 理由: この3つは git が無視するので、worktree には無い。無いと agent-files の検査が落ち、gate check は社内の語を調べずに通る
wt_prepare() {
  wt copy-from-main harness/tools/agent-files/render/node_modules harness/guardrails/confidential/internal-words harness/guardrails/command/production-words
}
