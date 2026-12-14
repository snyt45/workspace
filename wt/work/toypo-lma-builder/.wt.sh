app=lma.toypo
main_url=http://localhost:5173
work_name=$(wt name)
dev_url="http://$work_name.$app.localhost"

wt_setup() {
  wt copy-from-main config.json .env apps/core-spa/.env.local
  mise trust -q
  mise exec -- pnpm install
  # 理由: vite.config.ts は PROXY_TARGET を .env から読まないので、起動するときに渡す
  # 理由: pnpm dev だと portless がポートを渡せず、vite が 5173 で立つ
  lma_terminal=$(cd apps/core-spa && hc-bg start "$work_name-lma" env PROXY_TARGET=http://api.toypo.localhost \
    mise exec -- portless run --name "$app" --prefix "$work_name" pnpm exec vite)
  hc-bg wait "$lma_terminal" "$dev_url"
  portless-switch "$app" "$work_name"
  wt info url="http://$app.localhost" switch="portless-switch $app" lma="hc attach $lma_terminal" restart="hc-bg restart $lma_terminal"
}

wt_teardown() {
  portless-switch "$app" "$main_url"
  hc-bg stop
}
