app=api.toypo
main_url=http://localhost:3000
work_name=$(wt name)

wt_setup() {
  wt copy-from-main .env .bundle .tool-versions .claude vendor
  postgis_port=$(wt free-port 20000)
  redis_port=$(wt free-port 21000)
  rails_port=$(wt free-port 22000)
  compose_project="wt-toypo-api-$work_name"

  # 例: Rails → localhost:20000 → db-postgis:5432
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
DEFAULT_URL=http://localhost:$rails_port
EOF

  docker compose up -d db-postgis redis
  until docker compose exec -T db-postgis pg_isready -U root -q; do sleep 1; done
  mise trust -q
  PATH="/opt/homebrew/opt/libpq/bin:$PATH" mise exec -- bin/rails db:prepare

  # 理由: RAILS_DEVELOPMENT_HOSTS は .env に書くと Rails の読み込みが間に合わない
  # 理由: LMA の開発サーバーを経由した呼び出しは、LMA のホスト名が X-Forwarded-Host として Rails に届く
  # 理由: Rails の先頭の点は1段下までしか許さないので、.toypo.localhost だけでは feat-a.api.toypo.localhost が弾かれる
  rails_hosts=.api.toypo.localhost,.web.toypo.localhost,.lma.toypo.localhost
  rails_terminal=$(hc-bg start "$work_name-rails" env RAILS_DEVELOPMENT_HOSTS="$rails_hosts" \
    mise exec -- portless run --name "$app" --prefix "$work_name" --app-port "$rails_port" bin/rails s)
  sidekiq_terminal=$(hc-bg start "$work_name-sidekiq" mise exec -- bundle exec sidekiq -C config/sidekiq.yml)
  hc-bg wait "$rails_terminal" "http://localhost:$rails_port"

  portless-switch "$app" "$work_name"
  wt info url="http://$app.localhost" switch="portless-switch $app" \
    rails="hc attach $rails_terminal" sidekiq="hc attach $sidekiq_terminal" \
    restart="hc-bg restart $rails_terminal" log="$PWD/log/development.log" \
    local="http://localhost:$rails_port" db="localhost:$postgis_port" redis="localhost:$redis_port"
}

wt_teardown() {
  portless-switch "$app" "$main_url"
  hc-bg stop
  docker compose down -v
}
