app=toypo4store-web
# 例: feat-Foo_bar → feat-foo-bar
work_name=$(basename "$PWD" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '-')
terminal_label="wt=wt-$app-$work_name"
dev_url="http://$work_name.$app.localhost"

wt_setup() {
  wt copy-from-main .env.development.local
  wt trust-mise
  mise exec -- yarn install --frozen-lockfile
  start_dev_server
  wait_for_dev_server
  report_addresses
}

wt_teardown() {
  hc ls --json --label "$terminal_label" | jq -r '.terminals[].address' | xargs -n1 hc kill
}

start_dev_server() {
  dev_terminal=$(hc run --bg --json --no-parent --cwd "$PWD" --label "$terminal_label" -- \
    env BROWSER=none mise exec -- portless run --name "$app" --prefix "$work_name" yarn start |
    jq -r .address)
}

wait_for_dev_server() {
  for _ in $(seq 90); do
    if curl -sf -o /dev/null --max-time 30 "$dev_url"; then return 0; fi
    sleep 1
  done
  echo "The dev server did not answer at $dev_url. Last output of its terminal ($dev_terminal):" >&2
  hc read --lines 40 "$dev_terminal" | tail -n 20 >&2
  return 1
}

report_addresses() {
  cat << EOF
wt-info: url=$dev_url
wt-info: logs=hc ls --label $terminal_label
EOF
}
