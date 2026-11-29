#!/usr/bin/env bash
set -e
cd "$(dirname "$0")/.."
touch .env

add() {
  if ! grep -q "^$1=" .env; then
    echo "$1=$2" >> .env
    echo "añadida $1"
  fi
}

for s in AUTH CATALOG ORDERS; do
  add "${s}_APP_KEY" "base64:$(openssl rand -base64 32)"
  add "${s}_DB_PASSWORD" "$(openssl rand -hex 16)"
done
