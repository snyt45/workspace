app=lma.toypo
work_name=$(wt name)
dev_url="http://$work_name.$app.localhost"

wt_prepare() {
  wt copy-from-main config.json .env apps/core-spa/.env.local
  mise trust -q
  mise exec -- pnpm install
}

wt_start() {
  # 理由: vite.config.ts は PROXY_TARGET を .env から読まないので、起動するときに渡す
  # 理由: pnpm dev だと portless がポートを渡せず、vite が 5173 で立つ
  # 理由: wt ls がサーバーの状態を見るのはポート。--app-port で起動し直しても同じポートにし、
  # 理由: 起動中にもう一度 start しても合うように、wt info には portless が実際に使っているポートを出す
  lma_port=$(wt free-port 24000)
  lma_terminal=$(cd apps/core-spa && hc-bg start "$work_name-lma" env PROXY_TARGET=http://api.toypo.localhost \
    mise exec -- portless run --name "$app" --prefix "$work_name" \
    --app-port "$lma_port" pnpm exec vite)
  hc-bg wait "$lma_terminal" "$dev_url"
  lma_port=$(portless list --json | jq ".routes[] | select(.url == \"$dev_url\").port")
  portless-switch "$app" "$work_name"
  wt info url="http://$app.localhost" switch="portless-switch $app" lma="hc attach $lma_terminal" restart="hc-bg restart $lma_terminal" \
    local="http://localhost:$lma_port"
}

wt_stop() {
  portless-switch "$app" --stopped "$work_name"
  hc-bg stop
}
