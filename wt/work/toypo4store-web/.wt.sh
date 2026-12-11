app=toypo4store-web
work_name=$(wt name)
dev_url="http://$work_name.$app.localhost"

wt_setup() {
  wt copy-from-main .env.development.local
  mise trust -q
  mise exec -- yarn install --frozen-lockfile
  dev_terminal=$(wt-bg start env BROWSER=none mise exec -- portless run --name "$app" --prefix "$work_name" yarn start)
  wt-bg wait "$dev_url" "$dev_terminal"
  cat << EOF
wt-info: url=$dev_url
wt-info: logs=hc ls --label $(wt-bg label)
EOF
}

wt_teardown() {
  wt-bg stop
}
