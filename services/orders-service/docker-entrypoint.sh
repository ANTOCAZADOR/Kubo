#!/bin/sh
set -e
cd /var/www/html

if [ "${RUN_MIGRATIONS:-false}" = "true" ]; then
  runuser -u www-data -- php artisan migrate --force
fi

exec "$@"
