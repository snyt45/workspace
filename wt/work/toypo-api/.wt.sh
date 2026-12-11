# toypo-api の作業ごとの環境。wt が読む（実体: ~/.dotfiles/wt/work/toypo-api/.wt.sh）
# 作業ごとに、postgis と redis のコンテナ・Rails のサーバー・sidekiq を丸ごと別に立てる。
# DB 名はどの作業でも同じで、分けるのはポートと URL だけ。
#
# 置くとき: リポジトリの .git/info/exclude に .wt.sh と docker-compose.override.yml を足す
# （どちらもリポジトリにはコミットしない。.env は .gitignore 済み）

app=toypo-api
work_name=$(printf %s "$WT_SLUG" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '-') # URL に使える文字だけにする
compose_project="wt-$app-$work_name"
terminal_label="wt=$compose_project"
portless_domain="$app.localhost"

wt_setup() {
  copy_ignored_files_from_main
  choose_free_ports
  write_compose_override
  append_work_settings_to_env
  start_database_containers
  trust_mise_config
  prepare_database
  start_rails_server
  start_sidekiq
  report_addresses
}

wt_teardown() {
  kill_background_terminals
  remove_containers_and_volumes
}

# ───────── 準備 ─────────

copy_ignored_files_from_main() {
  for file in .env .bundle .tool-versions .claude; do
    if [ -e "$WT_MAIN/$file" ]; then cp -R "$WT_MAIN/$file" .; fi
  done
  if [ -d "$WT_MAIN/vendor" ]; then cp -Rc "$WT_MAIN/vendor" .; fi # -c: APFS の copy-on-write で速い
}

# 同じ作業なら毎回同じ番号になるように、名前から決めて、使われていれば次へずらす
choose_free_ports() {
  port_offset=$(($(printf %s "$work_name" | cksum | cut -d' ' -f1) % 1000))
  assign_ports
  while any_port_in_use; do
    port_offset=$(((port_offset + 1) % 1000))
    assign_ports
  done
}

assign_ports() {
  postgis_port=$((20000 + port_offset))
  redis_port=$((21000 + port_offset))
  rails_port=$((22000 + port_offset))
  local_api_url="http://localhost:$rails_port"
}

any_port_in_use() {
  port_in_use "$postgis_port" || port_in_use "$redis_port" || port_in_use "$rails_port"
}

port_in_use() { nc -z localhost "$1" 2> /dev/null; }

write_compose_override() {
  cat > docker-compose.override.yml << EOF
services:
  db-postgis:
    ports: !override ["$postgis_port:5432"]
  redis:
    ports: !override ["$redis_port:6379"]
EOF
}

# .env は後ろの行が勝つ。DEFAULT_URL は、API が QR・メール・画像の URL を組み立てるときの自分の住所
append_work_settings_to_env() {
  cat >> .env << EOF

COMPOSE_PROJECT_NAME=$compose_project
POSTGIS_DATABASE_URL=postgis://root:password@localhost:$postgis_port
REDIS_URL=redis://localhost:$redis_port
DEFAULT_URL=$local_api_url
EOF
}

# ───────── 起動 ─────────

start_database_containers() {
  docker compose up -d db-postgis redis
  until docker compose exec -T db-postgis pg_isready -U root -q; do sleep 1; done
}

trust_mise_config() { mise trust -q 2> /dev/null || true; }

# db:prepare は psql を呼ぶが、brew の libpq は PATH に入らない
prepare_database() {
  PATH="/opt/homebrew/opt/libpq/bin:$PATH" mise exec -- bin/rails db:prepare
}

# RAILS_DEVELOPMENT_HOSTS は .env に書くと読み込みが間に合わないので、起動時に渡す
start_rails_server() {
  run_in_background_terminal \
    env RAILS_DEVELOPMENT_HOSTS=".$portless_domain" \
    mise exec -- portless run --name "$app" --prefix "$work_name" --app-port "$rails_port" bin/rails s
}

start_sidekiq() {
  run_in_background_terminal mise exec -- bundle exec sidekiq -C config/sidekiq.yml
}

run_in_background_terminal() {
  hc run --bg --no-parent --cwd "$PWD" --label "$terminal_label" -- "$@"
}

# wt new と wt ls の JSON に載る。url は人がブラウザで開き、local はフロント（toypo4store-web / app）が接続する
report_addresses() {
  cat > "$WT_INFO" << EOF
url=https://$work_name.$portless_domain
local=$local_api_url
db=localhost:$postgis_port
redis=localhost:$redis_port
logs=hc ls --label $terminal_label
EOF
}

# ───────── 後始末 ─────────

kill_background_terminals() {
  hc ls --json --label "$terminal_label" | jq -r '.terminals[].address' | xargs -n1 hc kill
}

remove_containers_and_volumes() {
  docker compose -p "$compose_project" down -v
}
