app=web.toypo
main_url=http://localhost:3001
work_name=$(wt name)
dev_url="http://$work_name.$app.localhost"

wt_setup() {
  wt copy-from-main .env.development.local
  mise trust -q
  mise exec -- yarn install --frozen-lockfile
  store_terminal=$(hc-bg start "$work_name-store" env BROWSER=none mise exec -- portless run --name "$app" --prefix "$work_name" yarn start)
  hc-bg wait "$store_terminal" "$dev_url"
  portless-switch "$app" "$work_name"
  wt info url="http://$app.localhost" switch="portless-switch $app" \
    store="hc attach $store_terminal" restart="hc-bg restart $store_terminal"
}

wt_teardown() {
  portless-switch "$app" "$main_url"
  hc-bg stop
}
