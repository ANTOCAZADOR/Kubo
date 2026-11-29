#!/bin/sh
set -e
cd /var/www/html

if [ "${DB_CONNECTION:-sqlite}" = "sqlite" ]; then
  DB_FILE="${DB_DATABASE:-/var/www/html/database/database.sqlite}"
  mkdir -p "$(dirname "$DB_FILE")"
  [ -f "$DB_FILE" ] || touch "$DB_FILE"
  chown www-data:www-data "$DB_FILE" "$(dirname "$DB_FILE")"
fi

if [ "${RUN_MIGRATIONS:-false}" = "true" ]; then
  runuser -u www-data -- php artisan migrate --force
fi

exec "$@"
