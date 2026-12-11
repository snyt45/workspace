app=lma.toypo
work_name=$(wt name)
dev_url="http://$work_name.$app.localhost"

wt_setup() {
  wt copy-from-main config.json .env apps/core-spa/.env.local
  mise trust -q
  mise exec -- pnpm install
  start_dev_server
  hc-bg wait "$dev_url" "$lma_terminal"
  cat << EOF
wt-info: url=$dev_url
wt-info: lma=hc attach $lma_terminal
wt-info: restart=hc-bg restart lma
EOF
}

wt_teardown() {
  hc-bg stop
}

start_dev_server() {
  cd apps/core-spa
  # 理由: vite.config.ts は PROXY_TARGET を .env から読まないので、起動するときに渡す
  # 理由: pnpm dev だと portless がポートを渡せず、vite が 5173 で立つ
  lma_terminal=$(hc-bg start lma env PROXY_TARGET=http://api.toypo.localhost \
    mise exec -- portless run --name "$app" --prefix "$work_name" pnpm exec vite)
  cd ../..
}
