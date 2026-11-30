#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

restaurar() { kubectl -n tienda scale deployment/catalog-service --replicas=2 >/dev/null; }
trap restaurar EXIT

echo "== Experimento 2: caída total de catalog =="
echo "Hipótesis: con catalog caído, orders responde 503 controlado y rápido (sin colgarse ni dar 500),"
echo "y cuando catalog vuelve, el sistema se recupera solo, sin tocar orders."
kubectl -n tienda rollout status deployment/catalog-service --timeout=60s >/dev/null

OUT=$(mktemp)
chaos/measure.sh 70 orders "$OUT" &
M=$!

sleep 15
echo "[~15 s] Escalando catalog-service a 0 réplicas"
kubectl -n tienda scale deployment/catalog-service --replicas=0 >/dev/null

sleep 20
echo "[~35 s] Restaurando catalog-service a 2 réplicas"
restaurar

wait $M
echo
kubectl -n tienda get pods -l app=catalog-service
kubectl -n tienda get pods -l app=orders-service
