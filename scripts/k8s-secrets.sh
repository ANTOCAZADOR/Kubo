#!/usr/bin/env bash
set -e
cd "$(dirname "$0")/.."

[ -f .env ] || { echo "Falta .env, corre scripts/init-env.sh"; exit 1; }
set -a; . ./.env; set +a

for s in auth catalog orders; do
  U=$(echo "$s" | tr a-z A-Z)
  KEY_VAR="${U}_APP_KEY"; PASS_VAR="${U}_DB_PASSWORD"
  [ -n "${!KEY_VAR}" ] && [ -n "${!PASS_VAR}" ] || { echo "Faltan variables de $s en .env"; exit 1; }

  kubectl create secret generic "$s-secrets" -n tienda \
    --from-literal=APP_KEY="${!KEY_VAR}" \
    --from-literal=DB_PASSWORD="${!PASS_VAR}" \
    --dry-run=client -o yaml | kubectl apply -f -
done
