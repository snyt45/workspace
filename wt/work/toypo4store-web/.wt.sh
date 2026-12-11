app=web.toypo
work_name=$(wt name)
dev_url="http://$work_name.$app.localhost"

wt_setup() {
  wt copy-from-main .env.development.local
  mise trust -q
  mise exec -- yarn install --frozen-lockfile
  store_terminal=$(hc-bg start store env BROWSER=none mise exec -- portless run --name "$app" --prefix "$work_name" yarn start)
  hc-bg wait "$dev_url" "$store_terminal"
  cat << EOF
wt-info: url=$dev_url
wt-info: store=hc attach $store_terminal
wt-info: restart=hc-bg restart store
EOF
}

wt_teardown() {
  hc-bg stop
}
