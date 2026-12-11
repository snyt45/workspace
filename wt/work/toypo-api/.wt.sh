# 置くとき: リポジトリの .git/info/exclude に .wt.sh と docker-compose.override.yml を足す

. ~/.config/wt/common.sh

# 例: feat-Foo_bar → feat-foo-bar
url_safe_folder_name() {
  basename "$PWD" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '-'
}

app=toypo-api
work_name=$(url_safe_folder_name)
compose_project="wt-$app-$work_name"
terminal_label="wt=$compose_project"
portless_domain="$app.localhost"

wt_setup() {
  copy_from_main .env .bundle .tool-versions .claude vendor
  choose_free_ports
  write_compose_override
  override_env_settings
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

# 例: feat-a → postgis 20290 / redis 21290 / rails 22290（使われていれば 20291 / 21291 / 22291）
choose_free_ports() {
  port_offset=$(port_offset_from_work_name)
  assign_ports
  while any_port_in_use; do
    port_offset=$(((port_offset + 1) % 1000))
    assign_ports
  done
}

# 例: feat-a → 290
port_offset_from_work_name() {
  checksum=$(printf %s "$work_name" | cksum | cut -d' ' -f1)
  echo $((checksum % 1000))
}

assign_ports() {
  postgis_port=$((20000 + port_offset))
  redis_port=$((21000 + port_offset))
  rails_port=$((22000 + port_offset))
}

any_port_in_use() {
  port_in_use "$postgis_port" || port_in_use "$redis_port" || port_in_use "$rails_port"
}

port_in_use() { nc -z localhost "$1" 2> /dev/null; }

# 例: http://localhost:22290
local_api_url() { echo "http://localhost:$rails_port"; }

write_compose_override() {
  cat > docker-compose.override.yml << EOF
services:
  db-postgis:
    ports: !override ["$postgis_port:5432"]
  redis:
    ports: !override ["$redis_port:6379"]
EOF
}

override_env_settings() {
  cat >> .env << EOF

COMPOSE_PROJECT_NAME=$compose_project
POSTGIS_DATABASE_URL=postgis://root:password@localhost:$postgis_port
REDIS_URL=redis://localhost:$redis_port
DEFAULT_URL=$(local_api_url)
EOF
}

# ───────── 起動 ─────────

start_database_containers() {
  docker compose up -d db-postgis redis
  until docker compose exec -T db-postgis pg_isready -U root -q; do sleep 1; done
}

prepare_database() {
  psql_dir=/opt/homebrew/opt/libpq/bin
  PATH="$psql_dir:$PATH" mise exec -- bin/rails db:prepare
}

# RAILS_DEVELOPMENT_HOSTS は .env に書くと読み込みが間に合わない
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

report_addresses() {
  cat << EOF
wt-info: url=https://$work_name.$portless_domain
wt-info: local=$(local_api_url)
wt-info: db=localhost:$postgis_port
wt-info: redis=localhost:$redis_port
wt-info: logs=hc ls --label $terminal_label
EOF
}

# ───────── 後始末 ─────────

kill_background_terminals() {
  hc ls --json --label "$terminal_label" | jq -r '.terminals[].address' | xargs -n1 hc kill
}

remove_containers_and_volumes() {
  docker compose -p "$compose_project" down -v
}
