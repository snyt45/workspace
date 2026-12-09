# toypo-api の作業ごとの環境。wt が読む（実体: ~/.dotfiles/wt/work/toypo-api/.wt.sh）
# 他のリポジトリで使うときは、このファイルをコピーして中身を書き換える
#
# 作業ごとに、postgis と redis のコンテナ・Rails のサーバー・sidekiq を丸ごと別に立てる。
# DB 名はどの作業でも同じ。分けるのはポートと URL だけ。
#
# 置くとき: リポジトリの .git/info/exclude に .wt.sh と docker-compose.override.yml を足す
# （どちらもリポジトリにはコミットしない。.env は .gitignore 済み）

app=toypo-api # portless のアプリ名。URL は https://<name>.$app.localhost になる
# この作業の名前（英小文字・数字・ハイフン）。コンテナ・URL・サーバーの目印に同じ名前を使う
name=$(printf %s "$WT_SLUG" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '-')
project="wt-$app-$name" # compose のプロジェクト名。コンテナとボリュームはこの名前でまとまる
label="wt=$project"          # サーバーと sidekiq のターミナルに付ける hc のラベル

wt_setup() {
  copy_ignored_files
  choose_ports
  write_compose_override
  write_env

  docker compose up -d db-postgis redis
  until docker compose exec -T db-postgis pg_isready -U root -q; do sleep 1; done

  # db:prepare は db/structure.sql を psql で流す。brew の libpq は PATH に入らないので足す
  mise trust -q 2> /dev/null || true
  PATH="/opt/homebrew/opt/libpq/bin:$PATH" mise exec -- bin/rails db:prepare

  start_server_and_sidekiq
  write_info
}

wt_teardown() {
  hc ls --json --label "$label" | jq -r '.terminals[].address' | xargs -n1 hc kill
  docker compose -p "$project" down -v
}

# gitignore 済みのファイルをメインから持ってくる。vendor は APFS の copy-on-write で速くコピー
copy_ignored_files() {
  for f in .env .bundle .tool-versions .claude; do
    if [ -e "$WT_MAIN/$f" ]; then cp -R "$WT_MAIN/$f" .; fi
  done
  if [ -d "$WT_MAIN/vendor" ]; then cp -Rc "$WT_MAIN/vendor" .; fi
}

# 空いているポートを3つ決める（名前から決めるので、同じ作業なら毎回同じ番号）
choose_ports() {
  offset=$(($(printf %s "$name" | cksum | cut -d' ' -f1) % 1000))
  while port_in_use $((20000 + offset)) || port_in_use $((21000 + offset)) || port_in_use $((22000 + offset)); do
    offset=$(((offset + 1) % 1000))
  done
  postgis_port=$((20000 + offset))
  redis_port=$((21000 + offset))
  rails_port=$((22000 + offset))
}

port_in_use() { nc -z localhost "$1" 2> /dev/null; }

# コンテナのポートだけ差し替える。リポジトリの docker-compose.yml は変えない
write_compose_override() {
  cat > docker-compose.override.yml << EOF
services:
  db-postgis:
    ports: !override ["$postgis_port:5432"]
  redis:
    ports: !override ["$redis_port:6379"]
EOF
}

# Rails と compose に、この作業のコンテナを教える（.env は後ろの行が勝つ）。
# DEFAULT_URL は、API が QR・メール・画像の URL を組み立てるときの自分の住所
write_env() {
  cat >> .env << EOF

COMPOSE_PROJECT_NAME=$project
POSTGIS_DATABASE_URL=postgis://root:password@localhost:$postgis_port
REDIS_URL=redis://localhost:$redis_port
DEFAULT_URL=http://localhost:$rails_port
EOF
}

# hc の裏のターミナルで動かす。出力は hc read で読める。
# RAILS_DEVELOPMENT_HOSTS は、portless の URL を Rails に許可させる（.env では読み込みが間に合わない）
start_server_and_sidekiq() {
  hc run --bg --no-parent --cwd "$PWD" --label "$label" -- \
    env RAILS_DEVELOPMENT_HOSTS=".$app.localhost" \
    mise exec -- portless run --name "$app" --prefix "$name" --app-port "$rails_port" bin/rails s
  hc run --bg --no-parent --cwd "$PWD" --label "$label" -- \
    mise exec -- bundle exec sidekiq -C config/sidekiq.yml
}

# wt new と wt ls の JSON に載せる。
# url は人がブラウザで開く住所。local はフロント（toypo4store-web / app）の接続先に使う住所
write_info() {
  cat > "$WT_INFO" << EOF
url=https://$name.$app.localhost
local=http://localhost:$rails_port
db=localhost:$postgis_port
redis=localhost:$redis_port
logs=hc ls --label $label
EOF
}
