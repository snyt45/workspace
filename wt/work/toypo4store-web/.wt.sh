app=web.toypo
work_name=$(wt name)
dev_url="http://$work_name.$app.localhost"

wt_prepare() {
  wt copy-from-main .env.development.local
  mise trust -q
  mise exec -- yarn install --frozen-lockfile
}

wt_start() {
  # 理由: wt ls がサーバーの状態を見るのはポート。--app-port で起動し直しても同じポートにし、
  # 理由: 起動中にもう一度 start しても合うように、wt info には portless が実際に使っているポートを出す
  store_port=$(wt free-port 23000)
  store_terminal=$(hc-bg start "$work_name-store" env BROWSER=none mise exec -- portless run --name "$app" --prefix "$work_name" \
    --app-port "$store_port" yarn start)
  hc-bg wait "$store_terminal" "$dev_url"
  store_port=$(portless list --json | jq ".routes[] | select(.url == \"$dev_url\").port")
  portless-switch "$app" "$work_name"
  wt info url="http://$app.localhost" switch="portless-switch $app" \
    store="hc attach $store_terminal" restart="hc-bg restart $store_terminal" \
    local="http://localhost:$store_port"
}

wt_stop() {
  portless-switch "$app" --stopped "$work_name"
  hc-bg stop
}
