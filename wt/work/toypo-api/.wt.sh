app=api.toypo
work_name=$(wt name)
compose_project="wt-toypo-api-$work_name"

wt_setup() {
  wt copy-from-main .env .bundle .tool-versions .claude vendor
  choose_free_ports
  use_own_ports
  start_containers
  mise trust -q
  PATH="/opt/homebrew/opt/libpq/bin:$PATH" mise exec -- bin/rails db:prepare
  start_rails_and_sidekiq
  hc-bg wait "$rails_url" "$rails_terminal"
  report_addresses
}

wt_teardown() {
  hc-bg stop
  docker compose -p "$compose_project" down -v
}

# 例: 1つ目の worktree → postgis_port=20000 redis_port=21000 rails_port=22000
choose_free_ports() {
  rails_ports_of_other_worktrees=$(wt ls | jq -r '.[].local // empty | split(":") | last')
  offset=0
  while echo "$rails_ports_of_other_worktrees" | grep -qx $((22000 + offset)) ||
    is_listening $((20000 + offset)) || is_listening $((21000 + offset)) || is_listening $((22000 + offset)); do
    offset=$((offset + 1))
  done
  postgis_port=$((20000 + offset))
  redis_port=$((21000 + offset))
  rails_port=$((22000 + offset))
  rails_url="http://localhost:$rails_port"
}

is_listening() {
  nc -z localhost "$1" 2> /dev/null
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
  # 理由: LMA の開発サーバーを経由した呼び出しは、LMA のホスト名が X-Forwarded-Host として Rails に届く
  # 理由: Rails の先頭の点は1段下までしか許さないので、.toypo.localhost だけでは feat-a.api.toypo.localhost が弾かれる
  rails_terminal=$(hc-bg start rails env RAILS_DEVELOPMENT_HOSTS=.api.toypo.localhost,.web.toypo.localhost,.lma.toypo.localhost \
    mise exec -- portless run --name "$app" --prefix "$work_name" --app-port "$rails_port" bin/rails s)
  sidekiq_terminal=$(hc-bg start sidekiq mise exec -- bundle exec sidekiq -C config/sidekiq.yml)
}

report_addresses() {
  cat << EOF
wt-info: url=http://$work_name.$app.localhost
wt-info: rails=hc attach $rails_terminal
wt-info: sidekiq=hc attach $sidekiq_terminal
wt-info: restart=hc-bg restart rails
wt-info: log=$PWD/log/development.log
wt-info: local=$rails_url
wt-info: db=localhost:$postgis_port
wt-info: redis=localhost:$redis_port
EOF
}
