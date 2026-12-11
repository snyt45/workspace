app=toypo-api
# 例: feat-Foo_bar → feat-foo-bar
work_name=$(basename "$PWD" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '-')
compose_project="wt-$app-$work_name"
terminal_label="wt=$compose_project"

wt_setup() {
  require_portless_proxy
  wt copy-from-main .env .bundle .tool-versions .claude vendor
  choose_free_ports
  use_own_ports
  start_containers
  wt trust-mise
  PATH="/opt/homebrew/opt/libpq/bin:$PATH" mise exec -- bin/rails db:prepare
  start_rails_and_sidekiq
  wait_for_rails
  report_addresses
}

wt_teardown() {
  hc ls --json --label "$terminal_label" | jq -r '.terminals[].address' | xargs -n1 hc kill
  docker compose -p "$compose_project" down -v
}

require_portless_proxy() {
  if curl -sI --max-time 2 http://127.0.0.1:80 | grep -qi '^x-portless: 1'; then return 0; fi
  echo "portless proxy is not running over HTTP. Start it with: ~/.dotfiles/scripts/portless-proxy/install.sh" >&2
  return 1
}

# 例: 1つ目の worktree → postgis_port=20000 redis_port=21000 rails_port=22000
choose_free_ports() {
  rails_ports_of_other_worktrees=$(wt ls | jq -r '.[].local // empty | split(":") | last')
  offset=0
  while echo "$rails_ports_of_other_worktrees" | grep -qx $((22000 + offset)) ||
    nc -z localhost $((20000 + offset)) 2> /dev/null; do
    offset=$((offset + 1))
  done
  postgis_port=$((20000 + offset))
  redis_port=$((21000 + offset))
  rails_port=$((22000 + offset))
  rails_url="http://localhost:$rails_port"
}

# 例: Rails → localhost:20000 → db-postgis:5432
# 例: Rails → localhost:21000 → redis:6379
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
  rails_terminal=$(run_in_background env RAILS_DEVELOPMENT_HOSTS=".$app.localhost" \
    mise exec -- portless run --name "$app" --prefix "$work_name" --app-port "$rails_port" bin/rails s |
    jq -r .address)
  run_in_background mise exec -- bundle exec sidekiq -C config/sidekiq.yml
}

run_in_background() {
  hc run --bg --json --no-parent --cwd "$PWD" --label "$terminal_label" -- "$@"
}

wait_for_rails() {
  for _ in $(seq 90); do
    if curl -s -o /dev/null --max-time 30 "$rails_url"; then return 0; fi
    sleep 1
  done
  echo "Rails did not answer at $rails_url. Last output of its terminal ($rails_terminal):" >&2
  hc read --lines 40 "$rails_terminal" | tail -n 20 >&2
  return 1
}

report_addresses() {
  cat << EOF
wt-info: url=http://$work_name.$app.localhost
wt-info: local=$rails_url
wt-info: db=localhost:$postgis_port
wt-info: redis=localhost:$redis_port
wt-info: logs=hc ls --label $terminal_label
EOF
}
