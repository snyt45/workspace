wt_setup() {
  wt copy-from-main .env.development.local
  wt trust-mise
  mise exec -- yarn install --frozen-lockfile
}
