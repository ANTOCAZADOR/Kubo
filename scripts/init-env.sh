#!/usr/bin/env bash
set -e
cd "$(dirname "$0")/.."

if [ -f .env ]; then
  echo ".env ya existe, no se modifica"
  exit 0
fi

for s in AUTH CATALOG ORDERS; do
  echo "${s}_APP_KEY=base64:$(openssl rand -base64 32)"
done > .env

echo ".env creado con una APP_KEY por servicio"
