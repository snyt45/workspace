app=toypo-api
# 例: feat-Foo_bar → feat-foo-bar
work_name=$(basename "$PWD" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '-')
compose_project="wt-$app-$work_name"
terminal_label="wt=$compose_project"

wt_setup() {
  wt copy-from-main .env .bundle .tool-versions .claude vendor
  choose_free_ports
  use_own_ports
  start_containers
  wt trust-mise
  PATH="/opt/homebrew/opt/libpq/bin:$PATH" mise exec -- bin/rails db:prepare
  start_rails_and_sidekiq
  report_addresses
}

wt_teardown() {
  hc ls --json --label "$terminal_label" | jq -r '.terminals[].address' | xargs -n1 hc kill
  docker compose -p "$compose_project" down -v
}

# 例: feat-a → postgis_port=20290 redis_port=21290 rails_port=22290
choose_free_ports() {
  ports_assigned_to_other_worktrees=$(wt ls | jq -r '.[] | .db, .redis, .local | select(.) | split(":") | last')
  checksum=$(printf %s "$work_name" | cksum | cut -d' ' -f1)
  offset=$((checksum % 1000))
  while any_port_assigned_or_listening $((20000 + offset)) $((21000 + offset)) $((22000 + offset)); do
    offset=$(((offset + 1) % 1000))
  done
  postgis_port=$((20000 + offset))
  redis_port=$((21000 + offset))
  rails_port=$((22000 + offset))
  rails_url="http://localhost:$rails_port"
}

any_port_assigned_or_listening() {
  for port in "$@"; do
    if echo "$ports_assigned_to_other_worktrees" | grep -qx "$port"; then return 0; fi
    if nc -z localhost "$port" 2> /dev/null; then return 0; fi
  done
  return 1
}

# 例: Rails → localhost:20290 → db-postgis:5432
# 例: Rails → localhost:21290 → redis:6379
use_own_ports() {
  cat > docker-compose.override.yml << EOF
services:
  db-postgis:
    ports: !override ["$postgis_port:5432"]
  redis:
    ports: !override ["$redis_port:6379"]
EOF
  cat >> .env << EOF

COMPOSE_PROJECT_NAME=$compose_project
POSTGIS_DATABASE_URL=postgis://root:password@localhost:$postgis_port
REDIS_URL=redis://localhost:$redis_port
DEFAULT_URL=$rails_url
EOF
}

start_containers() {
  docker compose up -d db-postgis redis
  until docker compose exec -T db-postgis pg_isready -U root -q; do sleep 1; done
}

start_rails_and_sidekiq() {
  # 理由: RAILS_DEVELOPMENT_HOSTS は .env に書くと Rails の読み込みが間に合わない
  run_in_background env RAILS_DEVELOPMENT_HOSTS=".$app.localhost" \
    mise exec -- portless run --name "$app" --prefix "$work_name" --app-port "$rails_port" bin/rails s
  run_in_background mise exec -- bundle exec sidekiq -C config/sidekiq.yml
}

run_in_background() {
  hc run --bg --no-parent --cwd "$PWD" --label "$terminal_label" -- "$@"
}

report_addresses() {
  cat << EOF
wt-info: url=https://$work_name.$app.localhost
wt-info: local=$rails_url
wt-info: db=localhost:$postgis_port
wt-info: redis=localhost:$redis_port
wt-info: logs=hc ls --label $terminal_label
EOF
}
