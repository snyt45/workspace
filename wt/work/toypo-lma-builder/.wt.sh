wt_setup() {
  wt copy-from-main config.json .env apps/core-spa/.env.local
  wt trust-mise
  mise exec -- pnpm install
}
